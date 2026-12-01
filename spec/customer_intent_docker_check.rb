# Run with Rails runner inside Docker. Network fixtures and temporary database
# rows are confined to this verification process.
require 'securerandom'

%w[LEAD_TELEGRAM_BOT_TOKEN LEAD_TELEGRAM_CHAT_ID LEAD_ALERT_EMAIL].each { |key| ENV.delete(key) }

def assert_check(condition, description)
  raise "FAIL: #{description}" unless condition

  puts "PASS: #{description}"
end

def conversation(text, **metadata)
  LeadIntelligence::Conversation.new({ url: 'https://fixture.example.test/post', content: text }.merge(metadata))
end

classifier = LeadIntelligence::Classifier
filters = LeadIntelligence::IntentFilters.new
businesses = %w[devforge properties]
examples = {
  'I need a mobile application for my team' => 'mobile application development',
  'Can anyone recommend a UI/UX designer?' => 'UI/UX design',
  'We need a cybersecurity assessment' => 'cybersecurity services',
  'I am looking for a data analyst' => 'data analysis',
  'I want IT training' => 'technology training',
  'We need to automate our invoicing' => 'business automation',
  'I am looking to buy a home in Abuja' => 'property sourcing',
  'We need a real estate consultant in Lagos' => 'real estate consultancy'
}
examples.merge!({
  'We are looking for a part-time developer to build and maintain our client websites.' => 'website development',
  'Need a freelance developer to build our application.' => 'software development',
  'Looking for a contractor to redesign our company website.' => 'website development',
  'Seeking a React developer for a three-month application project.' => 'software development',
  'I need a plot in Rivers State.' => 'land purchase',
  'I want to buy land in Port Harcourt.' => 'land purchase'
})
examples.each do |text, service|
  result = classifier.call(conversation(text), businesses: businesses, filters: filters)
  assert_check(result&.fetch(:intent) == service, "recognized #{service}")
end
[
  'We offer website development. Looking for clients in Nigeria.',
  'Press release: We need a new corporate website',
  'Seeking work. I want software development contracts.',
  'I want to sell my property. Land for sale in Abuja.'
].each do |text|
  assert_check(classifier.call(conversation(text, title: text), businesses: businesses, filters: filters).nil?,
               "excluded promotion, job-seeker or news fixture")
end

{
  "I'm a freelance developer looking for work." => 'job_seeker',
  'Available for part-time React projects.' => 'job_seeker',
  "I'm looking for a remote developer job." => 'job_seeker',
  'Hire me to build your website.' => 'seller_provider',
  'Port Harcourt land for sale. Contact us today.' => 'seller_provider',
  'Plots available. We sell property in Rivers State.' => 'seller_provider',
  'Tutorial: how to build a website.' => 'informational',
  'We are looking for someone who knows how WordPress plugins grow.' => 'unknown',
  'We are looking for a WordPress Sales Support Specialist.' => 'buyer_hiring',
  'We need WordPress technical support.' => 'buyer_hiring'
}.each do |text, direction|
  row = conversation(text)
  assert_check(classifier.call(row,businesses:businesses).nil?, "ineligible: #{text}")
  assert_check(classifier.direction(row,businesses:businesses) == direction, "excluded #{direction}: #{text}")
end
mixed = conversation('We sell land. A client needs a plot in Port Harcourt. I need a plot for that client.')
assert_check(classifier.direction(mixed,businesses:businesses) == 'buyer_hiring','separate buyer request survives seller statement')
ng = classifier.call(conversation('I want to buy land in Port Harcourt'), businesses: businesses, filters: filters)
global = classifier.call(conversation('I want to buy land in Accra'), businesses: businesses, filters: filters)
assert_check(ng[:business] == 'properties' && ng[:score] == global[:score] + 10, 'Nigeria preferred while worldwide requests still qualify')

settings = {
  'allowed_hosts' => ['fixture.example.test'], 'blocked_hosts' => ['blocked.fixture.example.test'],
  'locations' => ['Rivers State'], 'location_mode' => 'require', 'languages' => ['en'],
  'keywords' => ['land'], 'exclude_keywords' => ['auction'], 'request_phrases' => ['abeg find me']
}
assert_check(LeadIntelligence::IntentFilters.valid?(settings), 'custom filter options validated')
strict = LeadIntelligence::IntentFilters.new(settings)
request = conversation('Abeg find me land in Rivers State', language: 'en-NG')
assert_check(strict.accepts?(request) && classifier.call(request, businesses: businesses, filters: strict)[:business] == 'properties',
             'locale, custom intent phrase, keyword and required location filters applied')
assert_check(!strict.accepts?(conversation('Abeg find me land in Rivers State')), 'missing source language rejected under strict filtering')
assert_check(!strict.accepts?(conversation('Abeg find me land in Rivers State', language: 'en', url: 'https://fixture.example.test.invalid/post')),
             'lookalike hostname excluded')
assert_check(!strict.accepts?(conversation('Abeg find me land auction in Rivers State', language: 'en')), 'excluded term filtered')
assert_check(!strict.accepts?(conversation('Abeg find me land in Lagos', language: 'en')), 'nonmatching required location excluded')

ActiveRecord::Base.transaction do
  username = "intentcheck_#{SecureRandom.hex(4)}"
  user = User.create!(username: username, email: "#{username}@example.test",
                      password: SecureRandom.hex(20), invitation_code: User::INVITATION_CODES.first)
  property = LeadIntelligence::Business.find_by!(key: 'properties')
  LeadIntelligence::Membership.create!(user: user, business: property, role: 'owner')
  payload = { url: 'https://fixture.example.test/property', language: 'en-NG',
              location: 'Rivers State', content: 'TEST ONLY — Abeg find me land in Rivers State' }
  intake = { user: user, source: 'TEST ONLY — buyer filter', business: 'properties', filters: strict, payload: payload }
  assert_check(LeadIntelligence::Discovery.ingest(**intake) == :created, 'scoped property request saved')
  saved = user.lead_intelligence_leads.find_by!(source_url: payload[:url])
  assert_check([saved.business, saved.priority, saved.score, saved.location] == ['properties', 'warm', 73, 'Rivers State'],
               'property score and supplied location persisted')
  assert_check(LeadIntelligence::Discovery.ingest(**intake) == :duplicate, 'scoped request replay deduplicated')

  agent = Agents::HackerNewsFreelanceAgent.new(user: user, name: 'TEST ONLY – HN collector')
  agent.options = agent.default_options.merge('thread_id' => 100, 'max_comments' => 3)
  agent.save!
  fixture = {
    100 => { 'type' => 'story', 'title' => 'Ask HN: Freelancer? Seeking freelancer? (TEST ONLY)', 'kids' => [101, 102, 103, 104] },
    101 => { 'type' => 'comment', 'parent' => 100, 'time' => Time.current.to_i, 'text' => 'SEEKING FREELANCER — TEST ONLY — I need a website' },
    102 => { 'type' => 'comment', 'parent' => 100, 'time' => Time.current.to_i, 'text' => 'SEEKING WORK — TEST ONLY' },
    103 => { 'type' => 'comment', 'parent' => 100, 'time' => 61.days.ago.to_i, 'text' => 'SEEKING FREELANCER — TEST ONLY' }
  }
  statuses = Faraday::Adapter::Test::Stubs.new do |stub|
    fixture.each do |id, body|
      stub.get("/v0/item/#{id}.json") { [200, {}, body] }
    end
  end
  agent.define_singleton_method(:faraday) do
    Faraday.new('https://hacker-news.firebaseio.com') { |connection| connection.adapter :test, statuses }
  end
  agent.check
  agent.check
  statuses.verify_stubbed_calls
  assert_check(agent.working? && agent.events.count == 1, 'collector rejected seller and stale posts and replay emitted no duplicate')
  event = agent.events.first
  assert_check(event.payload['url'].end_with?('id=101') && event.payload['date_published'].present?,
               'collector kept permalink and original timestamp')
  throttled = Faraday::Adapter::Test::Stubs.new { |stub| stub.get('/v0/item/100.json') { [429, {}, {}] } }
  agent.define_singleton_method(:faraday) do
    Faraday.new('https://hacker-news.firebaseio.com') { |connection| connection.adapter :test, throttled }
  end
  agent.check
  assert_check(!agent.working? && agent.logs.first.message.include?('HTTP 429'), 'API quota error visible in health and logs')

  collector = Agents::NigeriaDevelopmentNoticeAgent.new(user: user, name: 'TEST ONLY - Nigeria tenders')
  collector.options = collector.default_options
  collector.save!
  notice = { 'country_code' => 'NG', 'notice_type' => 'Request for Proposals',
    'publication_date' => Date.yesterday.strftime('%d-%b-%Y'), 'deadline_date' => Date.tomorrow.strftime('%d-%b-%Y'),
    'bid_description' => 'Development of a custom software application',
    'url' => 'https://projects.worldbank.org/en/projects-operations/procurement-detail/OP00000000' }
  rows = [notice, notice.merge('country_code'=>'GH'), notice.merge('deadline_date'=>'01-Jan-2000'), notice.except('url')]
  collector.define_singleton_method(:page) { |_skip, top| top == 1 ? {'count'=>rows.size} : {'data'=>rows} }
  2.times { collector.check }
  assert_check(collector.working? && collector.events.count == 1, 'Nigeria collector rejects expired, foreign and unlinked notices and deduplicates replays')
  parsed = LeadIntelligence::Conversation.new(collector.events.first.payload)
  assert_check(parsed.location == 'Nigeria' && classifier.call(parsed,businesses:['devforge'])[:business] == 'devforge', 'procurement event qualifies for DevForge')

  website = Agents::WebsiteAgent.new(user: user, name: 'TEST ONLY – authenticated collector')
  website.options = {
    'url' => 'https://fixture.example.test/search', 'type' => 'json', 'mode' => 'on_change',
    'expected_update_period_in_days' => '3'
  }
  website.save!
  denied = Faraday::Adapter::Test::Stubs.new do |stub|
    stub.get('/search') { [401, { 'X-Secret' => 'fixture-credential' }, 'fixture-credential'] }
  end
  website.define_singleton_method(:faraday) do
    Faraday.new('https://fixture.example.test') { |connection| connection.adapter :test, denied }
  end
  website.check
  message = website.logs.first.message
  assert_check(message.include?('HTTP 401') && message.exclude?('fixture-credential'),
               'authorized collector reports status without logging full response')
  raise ActiveRecord::Rollback
end
puts 'Fixture rows rolled back.'
