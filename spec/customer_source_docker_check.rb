# Isolated transport fixtures. All test accounts, agents, leads and receipts roll back.
db = ActiveRecord::Base.connection_db_config
abort 'Use disposable PostgreSQL' unless db.database == 'dfs1b_checks' && db.adapter == 'postgresql' &&
  db.configuration_hash[:host] == 'dfs423-test-pg'

Net::HTTP.prepend(Module.new do
  def start(*)
    raise 'Unexpected outbound HTTP in customer source verification'
  end
end)

%w[LEAD_TELEGRAM_BOT_TOKEN LEAD_ALERT_EMAIL LEAD_ALERT_EMAIL_DEVFORGE LEAD_ALERT_EMAIL_PROPERTIES].each { |key| ENV.delete(key) }
ActiveRecord::Base.transaction do
  name = "source_#{SecureRandom.hex(5)}"
  user = User.create!(username:name,email:"#{name}@example.test",password:SecureRandom.hex(24),invitation_code:User::INVITATION_CODES.first)
  business = LeadIntelligence::Business.find_by!(key:'devforge')
  LeadIntelligence::Membership.create!(user:user,business:business,role:'owner')
  agent = Agents::CustomerSourceAgent.new(user:user,name:'TEST ONLY search')
  agent.options = agent.default_options.merge('locations'=>['Lagos'])
  agent.save!
  agent.define_singleton_method(:get_json) do |endpoint, *_|
    if endpoint.include?('algolia')
      {'hits'=>[{'objectID'=>'123','comment_text'=>'We need a freelance developer'}, {'objectID'=>'124','comment_text'=>'I sell websites'}]}
    else
      {'id'=>123,'text'=>'TEST ONLY: We need a freelance developer to build our application in Lagos.', 'time'=>Time.now.to_i}
    end
  end
  agent.check
  raise 'Failed to ingest verified buyer' unless agent.working? && agent.memory['counts']['qualified']==1 && agent.memory['counts']['rejected']==1
  agent.check
  raise 'Failed to deduplicate' unless agent.memory['counts']['duplicates']==1 && user.lead_intelligence_leads.count==1
  success = agent.memory['last_success']
  agent.define_singleton_method(:get_json) { |*| raise IOError,'HTTP 429' }
  agent.check
  raise 'Failure masked' unless !agent.working? && agent.memory['last_success']==success && agent.memory['error']=='HTTP 429'
  agent.options = agent.options.merge('platform'=>'facebook_page','page_id'=>'123')
  agent.save!
  agent.check
  raise 'Missing credentials masked' unless agent.memory['error']=='Page ID or token missing'
  user.user_credentials.create!(credential_name:agent.credential_name,credential_value:'fixture-only')
  agent.define_singleton_method(:get_json) do |endpoint, _params, token|
    raise 'Expected owned page credential' unless token=='fixture-only'
    next({'id'=>'123'}) if endpoint.end_with?('/me')
    {'data'=>[{'from'=>{'id'=>'123'},'message'=>'Our own offer','permalink_url'=>'https://www.facebook.com/test'},
              {'id'=>'123_456','from'=>{'id'=>'456'},'message'=>'We need a professional website developer in Lagos.','created_time'=>Time.now.iso8601,'permalink_url'=>'https://www.facebook.com/test/posts/456'}]}
  end
  agent.check
  raise 'Page filtering failed' unless agent.memory['counts'].slice('qualified','rejected')=={'qualified'=>1,'rejected'=>1}
  verified = user.lead_intelligence_leads.find_by!(source_url:'https://news.ycombinator.com/item?id=123')
  replay = {url:verified.source_url+'&utm_source=another_feed',content:verified.content}
  raise 'Cross-source duplicate' unless LeadIntelligence::Discovery.ingest(user:user,source:'Other RSS',business:'devforge',payload:replay)==:duplicate
  agent.options = agent.options.merge('platform'=>'facebook_comments','locations'=>[])
  link = 'https://www.facebook.com/test/posts/789'
  row = {'id'=>'789_11','from'=>{'id'=>'611','name'=>'Fixture'},'created_time'=>Time.current.iso8601,
         'message'=>'Can anyone recommend someone who can put my business online? Our business is based in Lagos City.',
         'permalink_url'=>link+'?comment_id=11','comment_count'=>1}
  reply = row.merge('id'=>'789_12','message'=>'My current developer disappeared and my store is broken. Our business is based in Lagos City.',
                    'permalink_url'=>link+'?reply_comment_id=12')
  agent.define_singleton_method(:get_json) do |url, *_|
    case url.split('/').last(2)
    when ['123','posts'] then {'data'=>[{'id'=>'123_789','permalink_url'=>link}]}
    when ['123_789','comments'] then {'data'=>[row,row.merge('from'=>{'id'=>'123'}),row.except('from')]}
    when ['789_11','comments'] then {'data'=>[reply]}
    else
      raise 'Unexpected Facebook endpoint' unless url.end_with?('/me')
      {'id'=>'123'}
    end
  end
  raise 'Unverified comments can be enabled' if agent.valid?
  agent.verify_facebook_comments!
  raise 'Verified comments cannot be enabled' unless agent.valid?
  agent.save!
  messages = []
  LeadIntelligence::CompanyTelegram.define_singleton_method(:snapshot) do |company, event, reviewer_id:|
    :fixture if company == business && event == 'lead_alert' && reviewer_id == user.id
  end
  LeadIntelligence::CompanyTelegram.define_singleton_method(:deliver) do |lead:, event:, snapshot:|
    raise 'Unexpected notification' unless event == 'lead_alert' && snapshot == :fixture

    messages << LeadIntelligence::Alerts.message(lead)
  end
  agent.check
  raise 'Missing fixture Telegram alerts' unless messages.size == 2 && messages.all? { |m| m.include?(link) && m.include?('/lead_intelligence/') }
  raise "Comment and reply qualification: #{agent.memory['counts']}" unless agent.memory['counts'].slice('qualified','rejected')=={'qualified'=>2,'rejected'=>2}
  saved = user.lead_intelligence_leads.find_by!(source_url:reply['permalink_url'])
  raise 'Reply context lost' unless saved.analysis_details.dig('facebook','parent_comment_id')=='789_11' && saved.intent=='website maintenance'
  alerts_before = LeadIntelligence::AlertDelivery.count
  row['permalink_url'] += '&alias=1'
  agent.check
  raise 'Replay changed CRM or alerts' unless agent.memory['counts']['duplicates']==2 && LeadIntelligence::AlertDelivery.count==alerts_before && messages.size==2
  agent.define_singleton_method(:get_json) do |url, *_|
    next({'id'=>'123'}) if url.end_with?('/me')
    {'data'=>url.end_with?('/posts') ? [{'id'=>'123_789','permalink_url'=>link}] : []}
  end
  agent.check
  agent.save!
  agent.reload
  raise 'Zero-result scan lost' unless agent.working? && agent.memory['counts'].values_at('posts_inspected','comments_retrieved','replies_retrieved','qualified','duplicates') == [1,0,0,0,0]
  agent.options = agent.options.merge('platform'=>'facebook_page','page_id'=>'999')
  agent.check
  raise 'Wrong business Page accepted' unless agent.memory['error']=='Token does not belong to configured Page'
  rss = Agents::RssAgent.new(user:user,name:'TEST ONLY RSS health')
  rss.options = rss.default_options.merge('url'=>'https://fixture.example.test/feed')
  rss.save!
  rss.define_singleton_method(:faraday) { Object.new.tap { |client| client.define_singleton_method(:get) { |_| raise IOError,'Fixture download failed' } } }
  rss.check
  raise 'RSS failure was hidden' unless rss.memory['error']=='IOError' && rss.logs.any? { |entry| entry.message.include?('Failed to fetch https://fixture.example.test') }
  agent.save!
  require 'warden/test/helpers'
  Warden.test_mode!
  Warden.on_next_request { |proxy| proxy.set_user(user, scope: :user) }
  session = ActionDispatch::Integration::Session.new(Rails.application)
  session.host! 'localhost:3000'
  session.get('/lead_intelligence',params:{section:'Discovery',business:'devforge'})
  raise 'Missing source health in CRM' unless session.response.status==200 && session.response.body.include?('Token does not belong to configured Page') && session.response.body.include?(agent.name)
  adapter = ActiveJob::QueueAdapters::TestAdapter.new
  AgentCheckJob.queue_adapter = adapter
  inactive = agent.dup
  inactive.name = 'TEST ONLY disabled collector'
  inactive.disabled = true
  inactive.save!
  # A worker must never see the transactional fixture jobs.
  AgentCheckJob.enqueue_after_transaction_commit = false
  form = Nokogiri::HTML(session.response.body).css('form').find { |f| f.at_css('button')&.text == 'Scan sources now' }
  token = form.at_css('input[name=authenticity_token]')['value']
  session.post('/lead_intelligence/scan',params:{business:'devforge',section:'Discovery',authenticity_token:token})
  raise 'Bulk scan must enqueue only the eligible owned source' unless session.response.redirect? && adapter.enqueued_jobs.map { |j| j[:args].first } == [agent.id]
  Warden.test_reset!
  raise ActiveRecord::Rollback
end
puts 'PASS customer source classification, duplicate replay, geo scope, health and owned Page read fixtures'
