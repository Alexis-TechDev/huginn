require 'securerandom'

owner = User.find_by!(username: 'admin')
provider = owner.agents.find_by!(name: 'Lead analysis (ollama)')
raise 'Unexpected provider' unless provider.options.values_at('base_url', 'model') == ['http://host.docker.internal:11434/v1', 'qwen2.5:1.5b']
before = owner.lead_intelligence_leads.count
ActiveRecord::Base.transaction do
  username = "opscheck_#{SecureRandom.hex(4)}"
  reviewer = User.create!(username: username, email: "#{username}@example.test", password: SecureRandom.hex(16),
                         invitation_code: User::INVITATION_CODES.first)
  reviewer.lead_intelligence_memberships.create!(business: LeadIntelligence::Business.find_by!(key:'devforge'), role: 'owner')
  ENV.update('LEAD_TELEGRAM_BOT_TOKEN'=>'fixture','LEAD_TELEGRAM_CHAT_ID_DEVFORGE'=>'internal-fixture',
             'LEAD_ALERT_EMAIL_DEVFORGE'=>'review@example.test','EMAIL_FROM_ADDRESS'=>'sender@example.test')
  LeadIntelligenceMailer.delivery_method = :test
  telegram = []
  LeadIntelligence::Alerts.define_singleton_method(:telegram) { |body, chat_id:| telegram << [body, chat_id] }

  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  ingest = -> do
    LeadIntelligence::Discovery.ingest(user: reviewer, source: 'Synthetic project replay',
      payload: {url: 'https://fixture.example.test/request', title: 'Website request', content: 'We need a professional website developer for our business in Lagos.', published_at: Time.current},
      providers: [provider], business: 'devforge')
  end
  raise 'Expected qualified replay' unless ingest.call == :created
  lead = reviewer.lead_intelligence_leads.sole
  raise 'Ollama was not used' unless lead.analysis_details['method'] == 'provider'
  raise 'Unexpected classification' unless lead.business == 'devforge' && %w[hot warm].include?(lead.priority)
  raise 'Missing alert' unless telegram.length == 1 && ActionMailer::Base.deliveries.length == 1
  raise 'Replay unexpectedly duplicated' unless ingest.call == :duplicate && telegram.length == 1
  puts "PASS saved synthetic project replay using the configured provider interface, #{lead.intent}, #{lead.score}/#{lead.priority}, #{(Process.clock_gettime(Process::CLOCK_MONOTONIC)-started).round(2)}s including mock alerts"

  reviewer.user_credentials.create!(credential_name:'reviewer_telegram_chat_id_devforge', credential_value:'reviewer-fixture')
  agent = reviewer.agents.create!(type:'Agents::LeadFollowUpAgent', name:'Verification reviewer', options:{})
  lead.update!(status:'follow_up', next_follow_up_at:2.minutes.ago)
  2.times {AgentCheckJob.perform_now(agent.id)}
  raise 'Reminder replay was not deduplicated' unless telegram.size == 2 && ActionMailer::Base.deliveries.size == 2 &&
    LeadIntelligence::Reminder.where(lead:lead,state:'sent').count == 2
  raise 'Wrong reviewer' unless telegram.last.last == 'reviewer-fixture' && ActionMailer::Base.deliveries.last.to == [reviewer.email]
  lead.update!(next_follow_up_at:nil)
  AgentCheckJob.perform_now(agent.id)
  raise 'Canceled reminder delivered' unless telegram.size == 2 && ActionMailer::Base.deliveries.size == 2
  puts 'PASS both reminder channels once, correct reviewer and canceled schedule skipped'
  raise ActiveRecord::Rollback
end
raise 'Restored owner lead count changed' unless owner.lead_intelligence_leads.count == before
puts 'PASS owner leads preserved and replay fixtures rolled back.'
