# Run with Rails runner in Docker. Verification records are transactional.
require 'action_dispatch/testing/integration'
require 'securerandom'

def verify(condition, description)
  raise "FAIL: #{description}" unless condition

  puts "PASS: #{description}"
end

def post_form(session, path, fields = {})
  document = Nokogiri::HTML(session.response.body)
  form = document.css('form').find { |candidate| candidate['action'] == path && candidate['method'] == 'post' }
  token = form&.at_css('input[name="authenticity_token"]')&.[]('value')
  raise "Missing form or CSRF token for #{path}" unless token

  session.post(path, params: fields.merge(authenticity_token: token))
  verify(session.response.redirect?, "POST #{path} redirected")
  session.follow_redirect!
end

development_url = 'https://fixtures.example.test/devforge.rss'
properties_url = 'https://fixtures.example.test/properties.atom'
malformed_url = 'https://fixtures.example.test/malformed.rss'
timeout_url = 'https://fixtures.example.test/timeout.rss'
payloads = {
  development_url => <<~XML,
    <rss version="2.0"><channel><title>TEST ONLY – DevForge fixtures</title>
      <link>https://fixtures.example.test/</link><description>Automated test.</description>
      <item><guid isPermaLink="false">dev-1</guid><link>https://fixtures.example.test/web?utm_source=fixture#post</link>
        <title>TEST ONLY – I need a website this week</title>
        <description><![CDATA[<p>I need a website this week.</p><script>discard this</script>]]></description>
        <pubDate>Sat, 21 Nov 2026 10:00:00 GMT</pubDate></item>
      <item><guid isPermaLink="false">dev-2</guid><link>https://fixtures.example.test/web?utm_medium=rss</link>
        <title>TEST ONLY – I need a website this week</title></item>
      <item><guid isPermaLink="false">dev-3</guid><link>https://fixtures.example.test/wrong-business</link>
        <title>TEST ONLY – I want to buy land in Port Harcourt</title></item>
    </channel></rss>
  XML
  properties_url => <<~XML,
    <feed xmlns="http://www.w3.org/2005/Atom"><title>TEST ONLY – Properties fixtures</title>
      <id>urn:fixture:properties</id><updated>2026-11-21T10:00:00Z</updated>
      <entry><id>urn:fixture:land</id><title>TEST ONLY – I want to buy land in Port Harcourt</title>
        <link rel="alternate" href="https://fixtures.example.test/land"/>
        <published>2026-11-21T09:00:00Z</published><updated>2026-11-21T10:00:00Z</updated>
        <author><name>TEST ONLY – Fixture author</name></author></entry>
      <entry><id>urn:fixture:offer</id><title>TEST ONLY – Land for sale in Lagos</title>
        <link rel="alternate" href="https://fixtures.example.test/offer"/><updated>2026-11-21T10:00:00Z</updated></entry>
    </feed>
  XML
  malformed_url => '<rss><channel><title>Incomplete feed'
}

scanner = LeadIntelligence::FeedScanner
scanner.define_singleton_method(:fetch) do |uri|
  raise Net::OpenTimeout if uri.to_s == timeout_url

  payloads.fetch(uri.to_s)
end
%w[LEAD_TELEGRAM_BOT_TOKEN LEAD_TELEGRAM_CHAT_ID LEAD_ALERT_EMAIL].each { |key| ENV.delete(key) }

ActiveRecord::Base.transaction do
  username = "feedcheck_#{SecureRandom.hex(5)}"
  password = SecureRandom.hex(20)
  user = User.create!(username: username, email: "#{username}@example.test", password: password,
                      invitation_code: User::INVITATION_CODES.first)
  %w[devforge properties].each do |key|
    business = LeadIntelligence::Business.find_by!(key: key)
    LeadIntelligence::Membership.create!(user: user, business: business, role: 'owner')
  end

  session = ActionDispatch::Integration::Session.new(Rails.application)
  session.host! 'localhost:3000'
  session.get('/users/sign_in')
  verify(session.response.body.include?('Sign in · DFS Lead Intelligence System') &&
         session.response.body.include?('/dfs-brand/icon-32.png'), 'branded login and favicon metadata rendered')
  post_form(session, '/users/sign_in', user: { login: username, password: password })
  verify(session.request.path == '/' && session.response.body.include?('DFS Lead Intelligence System') &&
         !session.response.body.include?('Welcome to Huginn!'), 'fresh sign-in landed on the DFS dashboard at root')
  session.get('/')
  verify(session.response.status == 200 && session.response.body.include?('Discovery activity'), 'authenticated root rendered the DFS dashboard')
  dashboard = session.response.body
  {'/agents'=>'Agents','/scenarios'=>'Scenarios','/events'=>'Events','/user_credentials'=>'Credentials','/services'=>'Services'}.each do |path, name|
    verify(dashboard.include?(%Q{href="#{path}"}), "#{name} is linked from the DFS dashboard")
    session.get(path)
    verify(session.response.status == 200 && session.response.body.include?('dfs-tool-brand') &&
           session.response.body.include?('/dfs-brand/icon-32.png'), "#{name} retained access and loaded shared DFS branding")
  end
  session.get('/lead_intelligence')
  verify(session.response.status == 200, 'dashboard opened with test user authenticated')
  [
    ['TEST ONLY malformed feed', malformed_url, 'devforge'],
    ['TEST ONLY network timeout', timeout_url, 'properties'],
    ['TEST ONLY DevForge feed', development_url, 'devforge'],
    ['TEST ONLY Properties feed', properties_url, 'properties']
  ].each do |name, url, business|
    post_form(session, '/lead_intelligence', source: { name: name, feed_url: url, business: business })
  end
  verify(user.lead_intelligence_sources.count == 4, 'all four sources were registered through the dashboard')
  verify(!LeadIntelligence::Source.new(user: user, name: 'invalid', business: 'devforge',
                                     feed_url: 'http://example.test/feed').valid?, 'plain HTTP source rejected')

  post_form(session, '/lead_intelligence/scan')
  page = session.response.body
  verify(page.include?('5 scanned, 2 new leads, 1 duplicates, 2 irrelevant, 0 invalid, 2 source failures'),
         'first scan counted two leads, one in-feed duplicate, two irrelevant items and two failures')
  verify(page.include?('Nokogiri::XML::SyntaxError') && page.include?('Net::OpenTimeout'),
         'dashboard reported malformed feed and network timeout while healthy sources continued')
  verify(user.lead_intelligence_sources.where.not(last_scanned_at: nil).count == 2,
         'only successful sources recorded scan timestamps')
  leads = user.lead_intelligence_leads.reload.index_by(&:business)
  web = leads.fetch('devforge')
  land = leads.fetch('properties')
  verify([web.score, web.priority, land.score, land.priority] == [85, 'hot', 65, 'warm'],
         'correct business and scores persisted in PostgreSQL')
  verify(web.source_url.end_with?('?utm_source=fixture#post') && web.content.exclude?('discard this') &&
         web.source_published_at.utc.iso8601 == '2026-11-21T10:00:00Z' &&
         land.author == 'TEST ONLY – Fixture author' &&
         land.source_published_at.utc.iso8601 == '2026-11-21T09:00:00Z',
         'source URL, cleaned text, RSS date and Atom author/date normalized')
  verify(page.include?(web.title) && page.include?(land.title), 'both persisted test leads appeared on the dashboard')
  session.get('/lead_intelligence', params: { business: 'devforge' })
  verify(session.response.body.include?(web.title) && !session.response.body.include?(land.title),
         'DFS DevForge dashboard filter showed only its test lead')
  session.get('/lead_intelligence', params: { business: 'properties' })
  verify(session.response.body.include?(land.title) && !session.response.body.include?(web.title),
         'Alexis Prime Properties dashboard filter showed only its test lead')

  post_form(session, '/lead_intelligence/scan')
  verify(session.response.body.include?('5 scanned, 0 new leads, 3 duplicates, 2 irrelevant, 0 invalid, 2 source failures') &&
         user.lead_intelligence_leads.reload.count == 2, 'rescan rejected three entries and did not add CRM rows')

  path = '/lead_intelligence'
  %w[Overview Pipeline Analytics Discovery Intelligence Notifications Approvals Workflows Followups Settings].each do |section|
    session.get(path, params: {business: 'devforge', section: section})
    verify(session.response.status == 200 && !session.response.body.include?(land.title), "#{section} rendered in business scope")
  end
  session.get(path, params: {business:'devforge',section:'Analytics',days:90})
  verify(session.response.status == 200 && session.response.body.include?('Lead cohorts created in the last 90 days'), 'analytics date range controls cohort metrics')
  session.get(path, params: {business:'devforge',section:'Pipeline'})
  register = Nokogiri::HTML(session.response.body)
  board_link = register.css('a').find { |a| a.text == 'Board view' }
  verify(register.at_css('.lead-register') && !register.at_css('.board-scroll') && board_link, 'pipeline opens the classic register with a board option')
  session.get(board_link['href'])
  verify(session.response.status == 200 && session.response.body.include?('Sales pipeline board'), 'board switch opens the Kanban view')
  session.get(path, params: {business:'devforge',section:'Pipeline',lead_id:web.id})
  verify(session.response.status == 200 && session.response.body.include?('Lead intelligence') &&
    session.response.body.include?(web.source_url) && !session.response.body.include?(land.title), 'board selection opens an authorized lead inspector')
  csrf = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')['content']
  session.patch(lead_path = "/lead_intelligence/#{web.id}?business=devforge",
                params: {lead:{status:'qualified'}}, headers:{'X-CSRF-Token'=>csrf}, as: :json)
  verify(session.response.status == 200 && web.reload.status == 'qualified', 'Kanban PATCH saves Qualified in PostgreSQL')
  session.get(path, params:{business:'properties',section:'Pipeline',lead_id:web.id})
  verify(session.response.status == 404, 'inspector rejects a lead outside the business scope')
  session.get(path, params: {business:'devforge',section:'Pipeline',source:'missing-source'})
  verify(session.response.body.include?('No leads match this view.'), 'advanced source filter applies to lead register')
  session.get(path, params: {business:'devforge',days:30})
  verify(session.response.body.include?('Leads in 30 days'), 'scoped activity period control rendered')
  session.get(path, params: {business: 'devforge', q: 'no-match-text'})
  verify(!session.response.body.include?(web.title), 'search excluded unmatched leads')
  session.get("#{path}/export", params: {business: 'properties'})
  verify(session.response.body.include?(land.title) && !session.response.body.include?(web.title), 'CSV business isolation')
  detail = "#{path}/#{web.id}"
  session.get(detail, params: {business: 'devforge'})
  verify(session.response.status == 200 && session.response.body.include?(web.response_draft), 'detail shows stored draft')
  token = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')['content']
  session.post("#{detail}/outreach",params:{authenticity_token:token,business:'properties',conversation:{operation:'takeover',channel:'manual'}})
  verify(session.response.status == 404 && !web.reload.outreach_state['human_controlled'], 'restricted conversation takeover rejected')
  session.patch(detail, params: {authenticity_token:token,business:'devforge',lead:{note:'Rollback note',status:'converted',next_follow_up_at:'2027-01-01T10:30',approve:'1',draft_digest:Digest::SHA256.hexdigest(web.response_draft)}})
  verify(session.response.redirect? && web.reload.review_notes.last.fetch('text') == 'Rollback note' &&
         web.status == 'converted' && web.next_follow_up_at.present? && web.approved_draft == web.response_draft, 'note, conversion, schedule and manual approval persisted')
  session.get(path, params: {business:'devforge',section:'Approvals'})
  verify(!session.response.body.include?(web.title), 'approved draft cleared from queue')
  session.get(path, params: {business:'devforge',section:'Notifications'})
  post_form(session, "#{path}/integration", business:'devforge',operation:'channels',enabled:['email'])
  verify(user.lead_intelligence_memberships.joins(:business).find_by!(lead_intelligence_businesses:{key:'devforge'}).muted_channels == ['telegram'], 'business channel preference saved')
  provider = Agents::OpenaiLlmAgent.new(user:user, name:'Rollback provider', disabled:true)
  provider.options = provider.default_options
  provider.save!
  receiver = Agents::LeadDiscoveryAgent.create!(user:user, name:'Rollback receiver',
    options:{'business'=>'devforge','provider_agent_ids'=>[]})
  session.get(path, params:{business:'devforge',section:'Intelligence'})
  post_form(session, "#{path}/integration", business:'devforge',operation:'providers',receiver:receiver.id,primary:provider.id)
  verify(receiver.reload.providers.map(&:id) == [provider.id], 'owner selected provider on scoped receiver')
  Agents::OpenaiLlmAgent.define_method(:chat_completion) { |messages:| {'choices'=>[{'message'=>{'content'=>'{"ok":true}'}}]} }
  post_form(session, "#{path}/integration", business:'devforge',operation:'probe',provider:provider.id)
  verify(session.response.body.include?('Operation completed'), 'connection probe recognized mocked provider JSON')
  session.get(path, params:{business:'devforge',section:'Notifications'})
  ENV['LEAD_ALERT_EMAIL']='review@example.test'
  ENV['EMAIL_FROM_ADDRESS']='app@example.test'
  LeadIntelligenceMailer.delivery_method = :test
  post_form(session, "#{path}/integration", business:'devforge',operation:'email')
  verify(ActionMailer::Base.deliveries.last.to == ['review@example.test'] && ActionMailer::Base.deliveries.last.subject.include?('DFS Lead Intelligence'), 'SMTP test control invoked internal test mailbox')
  post_form(session, "#{path}/integration", business:'devforge',operation:'telegram')
  verify(session.response.body.include?('Operation failed'), 'unconfigured Telegram test reported failure')
  session.get(detail, params: {business:'properties'})
  verify(session.response.status == 404, 'cross-business detail rejected')
  verify(user.lead_intelligence_sources.all? { |s| s.scan_history.size == 2 }, 'both scan attempts recorded per source')
  raise ActiveRecord::Rollback
end
puts 'All fixture rows rolled back.'
