abort 'Disposable database required' unless ActiveRecord::Base.connection_db_config.database == 'dfs_company_access_checks'

def assert_check(condition, description)
  raise description unless condition
end

def document(browser)
  Nokogiri::HTML(browser.response.body)
end

def login(user, password)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! 'localhost:3000'
  browser.get('/users/sign_in')
  token = document(browser).at_css('meta[name="csrf-token"]')['content']
  browser.post('/users/sign_in', params: { authenticity_token: token, user: { login: user.username, password: password } })
  browser.get('/lead_intelligence')
  [browser, document(browser).at_css('meta[name="csrf-token"]')['content']]
end

ActiveRecord::Base.transaction do
  password = SecureRandom.hex(24)
  admin, outsider = %w[operator viewer].map do |name|
    User.create!(username: name, email: "#{name}@example.test", password: password,
                 admin: name == 'operator', invitation_code: User::INVITATION_CODES.first)
  end
  page, token = login(admin, password)
  other, other_token = login(outsider, password)
  profiles = '/admin/companies'
  fields = { name: 'Fixture Logistics', category: 'Delivery', services: 'Cold storage', search_keywords: 'refrigerated van' }
  other.post(profiles, params: { authenticity_token: other_token, company: fields })
  assert_check(other.response.redirect? && LeadIntelligence::Business.none?, 'Non-admin created profile')
  page.get("#{profiles}/new")
  assert_check(document(page).at_css('input[name="company[name]"]'), 'New profile form missing')
  page.post(profiles, params: { authenticity_token: token, company: fields.merge(services: '', search_keywords: '') })
  assert_check(page.response.status == 422 && LeadIntelligence::Business.none?, 'Blank terms accepted')
  clients = ['Fixture Logistics', 'Fixture Distribution'].map do |name|
    page.post(profiles, params: { authenticity_token: token, company: fields.merge(name: name) })
    company = LeadIntelligence::Business.find_by!(name: name)
    assert_check(company.memberships.sole.user == admin && company.memberships.sole.role == 'owner', 'Missing owner')
    policy = LeadIntelligence::GeographicPolicy
    company.create_geographic_policy!(revision: 1, settings: policy.normalize(
      {'coverage' => 'nationwide', 'matching' => 'strict', 'remote_services' => false,
       'targets' => [{'id' => 'offline:ng', 'priority' => 'primary', 'shape' => 'boundary'}]}))
    company
  end
  company = clients.first
  page.get(profiles)
  assert_check(document(page).css('a').any? { |link| link.text == 'Discovery sources' }, 'Missing link to sources')
  page.get('/lead_intelligence', params: { business: company.key, section: 'Discovery' })
  assert_check(page.response.status == 200 && document(page).at_css('[name="source[feed_url]"]'), 'Missing feed form')
  page.post('/lead_intelligence', params: { authenticity_token: token, business: company.key, source: {
    business: company.key, name: 'Fixture feed', feed_url: 'https://example.test/feed' } })
  assert_check(admin.lead_intelligence_sources.exists?(business: company.key), 'Company source registration failed')
  submit = lambda do |user, business, text, path|
    LeadIntelligence::Discovery.ingest(user: user, business: business, source: 'Fixture feed',
      payload: { url: "https://example.test/#{path}", title: text, content: "#{text}. Our company is based in Lagos City." })
  end
  request = 'We need a refrigerated van'
  assert_check(submit.call(outsider, company.key, request, 'one') == :irrelevant, 'Missing membership accepted')
  assert_check(submit.call(admin, nil, request, 'one') == :irrelevant, 'Unscoped input reached client')
  assert_check(submit.call(admin, company.key, 'We offer cold storage', 'offer') == :irrelevant, 'Seller accepted')
  clients.each do |client|
    assert_check(submit.call(admin, client.key, request, 'one') == :created, 'Missed scoped request')
    lead = admin.lead_intelligence_leads.find_by!(business: client.key)
    assert_check(lead.intent == 'refrigerated van' && lead.response_draft.include?(client.name), 'Incorrect company or intent')
    assert_check(submit.call(admin, client.key, request, 'one') == :duplicate, 'Missed duplicate')
  end
  page.patch("#{profiles}/#{company.id}", params: { authenticity_token: token, company: { search_keywords: 'pallet transport' } })
  assert_check(submit.call(admin, company.key, request, 'two') == :irrelevant, 'Removed keyword still matched')
  assert_check(submit.call(admin, company.key, 'I need pallet transport', 'three') == :created, 'Edited keyword ignored')
  assert_check(submit.call(admin, company.key, 'We need cold storage', 'four') == :created, 'Service ignored')
  feed = admin.lead_intelligence_sources.find_by!(business: company.key)
  LeadIntelligence::FeedScanner.define_singleton_method(:fetch) do |uri|
    raise 'Unexpected feed' unless uri.to_s == feed.feed_url
    <<~XML
      <rss version="2.0"><channel><title>Fixture</title><link>https://example.test/</link><description>Fixture</description>
        <item><title>We need pallet transport</title><description>We need pallet transport. Our company is based in Lagos City.</description><link>https://example.test/rss-buyer</link></item>
        <item><title>We offer cold storage</title><description>We offer cold storage</description><link>https://example.test/rss-seller</link></item>
      </channel></rss>
    XML
  end
  result = LeadIntelligence::FeedScanner.scan!(admin).sole
  assert_check(result.created == 1 && result.irrelevant == 1 && result.error.nil?, 'RSS scan ignored profile')
  assert_check(admin.lead_intelligence_leads.exists?(business: company.key, source_url: 'https://example.test/rss-buyer'), 'Source URL changed')
  LeadIntelligence::FeedScanner.define_singleton_method(:fetch) do |_uri|
    <<~XML
      <feed xmlns="http://www.w3.org/2005/Atom"><title>Fixture</title><id>urn:dfs:feed</id>
        <entry><id>urn:dfs:entry</id><title>We need cold storage</title>
          <link href="https://example.test/atom-buyer"/><summary>We need cold storage. Our company is based in Lagos City.</summary>
        </entry>
      </feed>
    XML
  end
  atom_result = LeadIntelligence::FeedScanner.scan!(admin).sole
  assert_check(atom_result.created == 1 && atom_result.error.nil?, 'Atom scan ignored profile')
  company.update!(active: false)
  assert_check(submit.call(admin, company.key, 'We need cold storage', 'inactive') == :irrelevant, 'Inactive client accepted')
  LeadIntelligence::FeedScanner.define_singleton_method(:fetch) { |_uri| raise 'Inactive feed was fetched' }
  inactive_result = LeadIntelligence::FeedScanner.scan!(admin).sole
  assert_check(inactive_result.scanned.zero? && inactive_result.error.present?, 'Inactive client feed was scanned')
  raise ActiveRecord::Rollback
end
puts 'Company profile, access, source and lead matching checks passed'
