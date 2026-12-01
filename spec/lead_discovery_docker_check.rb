# Run with Rails runner inside Docker. All database changes are rolled back.
require 'securerandom'

def check(condition, message)
  raise "FAIL: #{message}" unless condition
  puts "PASS: #{message}"
end

def rss_agent(user, name, url)
  agent = Agents::RssAgent.new(user: user, name: name)
  agent.options = agent.default_options.merge('url' => url, 'clean' => 'true')
  agent.save!
  agent
end

def llm_agent(user, name, url, model)
  agent = Agents::OpenaiLlmAgent.new(user: user, name: name, disabled: true)
  agent.options = agent.default_options.merge('base_url' => url, 'model' => model, 'api_key' => 'test-only')
  agent.save!
  agent
end

# Disable internal notification transports for fixture and live verification.
%w[LEAD_TELEGRAM_BOT_TOKEN LEAD_TELEGRAM_CHAT_ID LEAD_ALERT_EMAIL].each { |key| ENV.delete(key) }

ActiveRecord::Base.transaction do
  username = "discovery_#{SecureRandom.hex(5)}"
  user = User.create!(username: username, email: "#{username}@example.test",
                      password: SecureRandom.hex(20), invitation_code: User::INVITATION_CODES.first)
  { 'devforge' => 'DFS DevForge', 'properties' => 'Alexis Prime Properties' }.each do |key, name|
    business = LeadIntelligence::Business.find_or_create_by!(key: key) do |record|
      record.name = name
      record.category = key
    end
    LeadIntelligence::Membership.create!(user: user, business: business, role: 'owner')
  end

  sink = Agents::LeadDiscoveryAgent.create!(user: user, name: 'TEST Lead discovery', options: { 'provider_agent_ids' => [] })
  live_url = ENV['LEAD_DISCOVERY_LIVE_FEED']
  if live_url
    rss = rss_agent(user, 'PUBLIC RSS — verification only', live_url)
    sink.sources << rss
    rss.check
    check(rss.events.count.positive?, 'public RSS returned parseable events')
    AgentReceiveJob.perform_now(sink.id, rss.events.ids)
    check(!sink.reload.recent_error_logs?, 'public RSS events were processed by the CRM receiver')
    puts "Live feed: #{rss.events.count} events, #{user.lead_intelligence_leads.count} qualified leads before rollback"
  else
    url = 'https://sample.example.test/feed.xml'
    rss = rss_agent(user, 'TEST FIXTURE ONLY — RSS', url)
    sink.sources << rss
    body = File.read(ENV.fetch('LEAD_DISCOVERY_SAMPLE'))
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/feed.xml') { [200, { 'Content-Type' => 'application/rss+xml' }, body] }
    end
    transport = Faraday.new(url: url) { |builder| builder.adapter :test, stubs }
    rss.define_singleton_method(:faraday) { transport }
    rss.check
    stubs.verify_stubbed_calls
    check(rss.events.count == 7, 'native RSS agent emitted all seven labeled fixture items')
    AgentReceiveJob.perform_now(sink.id, rss.events.ids)
    leads = user.lead_intelligence_leads.index_by(&:intent)
    expected = {
      'website development' => %w[devforge hot],
      'software development' => %w[devforge warm],
      'technology training' => %w[devforge warm],
      'land purchase' => %w[properties warm],
      'property sourcing' => %w[properties warm],
      'real estate investment' => %w[properties cold]
    }
    check(leads.transform_values { |lead| [lead.business, lead.priority] } == expected,
          'six service requests classified across both businesses and seller post excluded')
    website = leads.fetch('website development')
    check(website.source_url.end_with?('?utm_source=rss#request') && website.source_published_at.present? &&
          website.content.exclude?('ignore me') && website.response_draft.include?('DFS DevForge'),
          'original URL and date retained, markup removed, draft stored')

    website_agent = Agents::WebsiteAgent.new(user: user, name: 'TEST Website')
    website_agent.options = website_agent.default_options.merge(
      'url' => 'https://sample.example.test/page', 'type' => 'html', 'mode' => 'all',
      'extract' => {
        'url' => { 'css' => 'a', 'value' => '@href' },
        'title' => { 'css' => 'a', 'value' => 'normalize-space(.)' }
      }
    )
    website_agent.save!
    html_stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/page') do
        [200, { 'Content-Type' => 'text/html' },
         '<a href="https://sample.example.test/website?utm_campaign=website">I need a website this week</a>']
      end
    end
    html_client = Faraday.new('https://sample.example.test') { |builder| builder.adapter :test, html_stubs }
    website_agent.define_singleton_method(:faraday) { html_client }
    sink.sources << website_agent
    website_agent.check
    html_stubs.verify_stubbed_calls
    check(website_agent.events.count == 1, 'native Website Agent extracted a normalized HTML event')
    AgentReceiveJob.perform_now(sink.id, website_agent.events.ids + rss.events.ids)
    check(user.lead_intelligence_leads.count == 6, 'Website event and RSS replay did not create another lead')

    atom = rss_agent(user, 'TEST Atom', 'https://sample.example.test/atom.xml')
    atom_stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/atom.xml') do
        [200, { 'Content-Type' => 'application/atom+xml' }, <<~XML]
          <feed xmlns="http://www.w3.org/2005/Atom">
            <title>TEST FIXTURE ONLY — Atom</title><id>urn:sample:feed</id><updated>2026-11-21T10:00:00Z</updated>
            <entry><id>urn:sample:website</id><title>I need a website this week</title>
              <link href="https://sample.example.test/website"/><updated>2026-11-21T10:00:00Z</updated>
            </entry>
          </feed>
        XML
      end
    end
    atom_client = Faraday.new('https://sample.example.test') { |builder| builder.adapter :test, atom_stubs }
    atom.define_singleton_method(:faraday) { atom_client }
    sink.sources << atom
    atom.check
    atom_stubs.verify_stubbed_calls
    check(atom.events.count == 1, 'native RSS agent read Atom')
    AgentReceiveJob.perform_now(sink.id, atom.events.ids)
    check(user.lead_intelligence_leads.count == 6, 'Atom copy used the same conversation identity')

    deliveries = []
    LeadIntelligenceMailer.define_singleton_method(:alert) do |lead_id, user_id|
      Object.new.tap do |delivery|
        delivery.define_singleton_method(:deliver_now) { deliveries << [lead_id, user_id] }
      end
    end
    ENV['EMAIL_FROM_ADDRESS'] = 'sender@example.test'
    ENV['LEAD_ALERT_EMAIL'] = 'alerts@example.test'
    2.times { LeadIntelligence::Processor.notify!(website) }
    check(deliveries == [[website.id, user.id]], 'repeated alert attempts claimed one delivery only')
    ENV.delete('LEAD_ALERT_EMAIL')

    conversation = LeadIntelligence::Conversation.new(url: website.source_url, content: website.content)
    primary = llm_agent(user, 'TEST OpenAI', 'https://api.openai.com/v1', 'test-openai')
    fallback = llm_agent(user, 'TEST Ollama', 'http://ollama.test:11434/v1', 'test-ollama')
    provider_stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post('https://api.openai.com/v1/chat/completions') { [503, {}, { 'error' => 'fixture unavailable' }] }
      stub.post('http://ollama.test:11434/v1/chat/completions') do |request|
        check(request.body['model'] == 'test-ollama' && request.body['messages'].last[:content].include?(website.content),
              'fallback received model and normalized text')
        result = { score: 88, reason: 'Fixture result', draft: 'Fixture draft for human review' }.to_json
        [200, {}, { 'choices' => [{ 'message' => { 'content' => result } }] }]
      end
    end
    client = Faraday.new { |builder| builder.adapter :test, provider_stubs }
    [primary, fallback].each { |agent| agent.define_singleton_method(:build_openai_connection) { client } }
    classification = LeadIntelligence::Classifier.call(conversation, businesses: ['devforge'])
    result = LeadIntelligence::ProviderAnalysis.call(conversation, classification, [primary, fallback])
    provider_stubs.verify_stubbed_calls
    check(result[:score] == 88 && result[:response_draft].start_with?('Fixture'),
          'OpenAI-shaped HTTP failure falls back to Ollama-shaped response through the existing LLM agent')
  end

  raise ActiveRecord::Rollback
end
puts 'Verification data rolled back.'
