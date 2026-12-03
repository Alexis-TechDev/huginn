# Production Rails runner with transaction rollback and in-process transports.
ActiveRecord::Base.transaction do
  user = User.find_by!(username: 'admin')
  ENV.update('LEAD_TELEGRAM_BOT_TOKEN' => 'fixture', 'LEAD_TELEGRAM_CHAT_ID' => 'fixture',
             'LEAD_ALERT_EMAIL' => 'review@example.test', 'EMAIL_FROM_ADDRESS' => 'app@example.test')
  LeadIntelligenceMailer.delivery_method = :test
  calls = []
  failing = false
  transport = Object.new
  transport.define_singleton_method(:request) do |request|
    calls << URI.decode_www_form(request.body).to_h
    raise Net::ReadTimeout if failing
    Net::HTTPOK.new('1.1', '200', 'OK').tap { |r| r.define_singleton_method(:body) { '{"ok":true}' } }
  end
  original_http_new = Net::HTTP.method(:new)
  Net::HTTP.define_singleton_method(:new) do |*args|
    original_http_new.call(*args).tap { |client| client.define_singleton_method(:start) { |&block| block.call(transport) } }
  end
  provider = Struct.new(:id, :options).new(0, { 'lead_retry_limit' => 1, 'base_url' => 'http://host.docker.internal:11434/v1' })
  attempts = 0
  provider.define_singleton_method(:chat_completion) do |messages:|
    raise 'Inference ran before initial alert' if calls.empty?
    attempts += 1
    raise Faraday::TimeoutError
  end
  input = {url: 'https://fixture.example.test/alert-workflow', content: 'We need a website this week. Our budget is NGN 10000.', location: 'Lagos'}
  ingest = -> { LeadIntelligence::Discovery.ingest(user: user, source: 'Rollback fixture', payload: input, providers: [provider]) }
  raise unless ingest.call == :created && ingest.call == :duplicate
  lead = user.lead_intelligence_leads.find_by!(source_url: input[:url])
  raise unless attempts == 2 && lead.priority == 'hot' && lead.analysis_details.values_at('method', 'urgency', 'location', 'stated_budget') == ['rules', 'this week', 'Lagos', 'budget is NGN 10000']
  raise unless calls.size == 1 && lead.alert_status == {'telegram' => 'sent', 'email' => 'sent'}
  message = calls.first.fetch('text')
  mail = ActionMailer::Base.deliveries.fetch(0)
  raise unless mail.to == ['review@example.test'] && mail.body.decoded == message
  raise unless ['DFS DevForge', lead.score.to_s, input[:url], input[:content], "/lead_intelligence/#{lead.id}"].all? { |value| message.include?(value) }
  puts 'PASS Hot dual delivery, correct internal payload, deduplication, timeout retry and grounded local fallback'
  ENV['LEAD_ALERT_EMAIL_PROPERTIES'] = 'property-review@example.test'
  ENV['LEAD_TELEGRAM_CHAT_ID_PROPERTIES'] = 'property-chat'
  failing = true
  input.replace(url: 'https://fixture.example.test/warm', content: 'We need a residential plot in Lagos.')
  raise unless ingest.call == :created && ingest.call == :duplicate
  warm = user.lead_intelligence_leads.find_by!(source_url: input[:url])
  raise unless warm.priority == 'warm' && warm.alert_status == {'telegram' => 'unconfirmed', 'email' => 'sent'}
  raise unless calls.last.fetch('chat_id') == 'property-chat' && ActionMailer::Base.deliveries.last.to == ['property-review@example.test']
  raise unless message.include?('Urgency: this week')
  audits = LeadIntelligence::AlertDelivery.where(lead_id: [lead.id, warm.id])
  raise unless audits.count == 4 && audits.find_by!(lead: warm, channel: 'telegram').error_class == 'Net::ReadTimeout'
  puts 'PASS independent destinations and persisted delivery history'
  puts 'PASS Warm email after ambiguous Telegram failure, replay suppressed'
  input.replace(url: 'https://fixture.example.test/cold', content: 'Considering a property investment.')
  raise unless ingest.call == :created && calls.size == 2 && ActionMailer::Base.deliveries.size == 2
  puts 'PASS Cold lead retained without alerts'
  raise ActiveRecord::Rollback
end
