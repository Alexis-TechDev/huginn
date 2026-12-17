# Synthetic requests only. Run in a separate Rails runner process.
db = ActiveRecord::Base.connection_db_config
abort 'Disposable PostgreSQL required' unless db.database == 'dfs1b_checks' &&
  db.adapter == 'postgresql' && db.configuration_hash[:host] == 'dfs423-test-pg'

module AdmissionFixtures
  def self.policy(area, exclude: nil, remote: 'disabled', coverage: 'selected')
    targets = [{'id' => "offline:#{area}", 'priority' => 'primary', 'shape' => 'boundary'}]
    targets << {'id' => "offline:#{exclude}", 'priority' => 'excluded', 'shape' => 'boundary'} if exclude
    LeadIntelligence::GeographicPolicy.normalize({'targets' => targets, 'matching' => 'strict',
      'coverage' => coverage, 'remote_scope' => remote, 'remote_services' => remote != 'disabled',
      'remote_countries' => remote == 'countries' ? ['offline:ng'] : []})
  end
end

notified = []
LeadIntelligence::Processor.singleton_class.prepend(Module.new do
  define_method(:notify!) { |lead| notified << lead.source_url }
end)
LeadIntelligence::AiManagement.prepend(Module.new do
  def analyze!(*)
    nil
  end
end)

local = AdmissionFixtures.policy('ng', exclude: 'gh')
domestic = AdmissionFixtures.policy('ng', remote: 'worldwide')
countries = AdmissionFixtures.policy('ng', remote: 'countries', coverage: 'remote')
world = AdmissionFixtures.policy('ng', remote: 'worldwide', coverage: 'remote')
rivers = AdmissionFixtures.policy('ng-rivers', exclude: 'gh')
request = 'We need a website in Abuja.'
disabled = AdmissionFixtures.policy('ng', coverage: 'remote')
markets = AdmissionFixtures.policy('ng', coverage: 'remote', remote: 'markets')
other = AdmissionFixtures.policy('ng', exclude: 'gb')
cases = [
  ['A', local, "#{request} Currently, we live in Ghana.", 'excluded'],
  ['B', local, "#{request} At present our office is in Ghana.", 'excluded'],
  ['C', local, "#{request} Ghana is where we live.", 'excluded'],
  ['D', countries, 'We need a website inspired by a studio in Abuja. Remote only.', 'review'],
  ['E', world, 'We need a website. If our board agrees, we can proceed and we are open to remote work.', 'outside'],
  ['F', domestic, "#{request} Delivery to Ghana. Remote is fine.", 'outside'],
  ['fronted residence', other, "#{request} In the United Kingdom, we live.", 'excluded'],
  ['inverted office', other, "#{request} Great Britain is where our office is based.", 'excluded'],
  ['opaque place', local, "#{request} Ghana remains our operational hub.", 'review'],
  ['repeated place', local, "#{request} Abuja remains our operational hub.", 'review'],
  ['unqualified alias', domestic, 'We need a website in Lagos.', 'primary'],
  ['unknown qualifier', domestic, 'We need a website in Lagos City, Unknown County.', 'unknown'],
  ['contradictory', domestic, 'We need a website in Abuja or in Lagos City.', 'conflicting'],
  ['service abroad', domestic, 'We need a website in United Kingdom. We live in Abuja. Remote is fine.', 'outside'],
  ['foreign delivery', domestic, 'I need a custom app in Lagos City. Ship to Benin.', 'outside'],
  ['conditional conjunction', world, 'We need a website. Unless we lose funding, we can start and remote is fine.', 'outside'],
  ['remote question', world, 'I need a custom app. Are you available and remote is fine?', 'outside'],
  ['remote denial', world, 'I need a custom app. We cannot work remotely.', 'outside'],
  ['prior remote', world, 'I need a custom app. Previously we worked remotely.', 'outside'],
  ['third party remote', world, 'We need a website. Our partner prefers remote work.', 'outside'],
  ['comparison', countries, 'I need a website similar to a shop in Lagos City. Fully remote.', 'review'],
  ['foreign reference', local, "#{request} Our cousin lives in Ghana.", 'primary'],
  ['prior address', local, "#{request} We were based in Ghana.", 'primary'],
  ['local service', local, 'We need a website in Lagos City. Our office is in Abuja.', 'primary'],
  ['worldwide', world, 'We need a custom app. We live in Benin. Remote only.', 'remote'],
  ['country permitted', countries, 'I need a custom app. We live in Abuja. Remote only.', 'remote'],
  ['country denied', countries, 'I need a custom app. We live in Benin. Remote only.', 'outside'],
  ['disabled', disabled, 'We need a website in Lagos City. Remote only.', 'outside'],
  ['approved market', markets, 'I need a website in Abuja. Remote is fine.', 'remote'],
  ['overseas property buyer', rivers, 'Ghana is where we live. I need to buy land in Rukpoku.', 'primary'],
  ['property trip', rivers, 'I visited Ghana. I want to buy land in Aluu.', 'primary'],
  ['family reference', rivers, 'I need to buy land. My family lives in Aluu. The property is in Ghana.', 'excluded'],
  ['missing destination', rivers, 'I need to buy land. Our office is in Aluu.', 'review'],
  ['unparsed title', domestic, 'I need a website in Abuja.', 'review', 'Ghana operations'],
  ['unrelated service', domestic, 'I need a website. We need a caterer in Abuja.', 'review'],
  ['foreign project reference', countries, 'I need a website featuring an agency in Lagos City. Remote only.', 'review'],
  ['qualified alias', domestic, 'We need a website in Port-Harcourt City.', 'primary'],
  ['uncertain remote delivery', domestic, 'I need a website in Abuja. Delivery to an undisclosed area. Remote is fine.', 'review'],
  ['opaque alias', other, "#{request} United-Kingdom operations.", 'review'],
  ['mixed historical claim', local, "#{request} We were based in Benin, now in Ghana.", 'review'],
  ['mixed example', local, "#{request} We need a website like the one in Lagos, delivery to Ghana.", 'review'],
  ['truncated evidence', domestic, "#{request} #{'x' * 30_000} Delivery to Benin.", 'review']
]

ActiveRecord::Base.transaction do
  name = "guard_#{SecureRandom.hex(6)}"
  user = User.create!(username: name, email: "#{name}@example.test", password: SecureRandom.hex(24),
    invitation_code: User::INVITATION_CODES.first)
  companies = %w[devforge properties].index_with do |key|
    company = LeadIntelligence::Business.for_key(key)
    company.memberships.create!(user: user, role: 'owner')
    company
  end
  failures = []
  counts = Hash.new(0)
  cases.each_with_index do |(label, settings, text, expected, title), index|
    company = companies.fetch(settings.equal?(rivers) ? 'properties' : 'devforge')
    policy = company.geographic_policy || company.build_geographic_policy
    policy.update!(settings: settings, revision: index + 1)
    url = "https://example.test/guard/#{index}"
    payload = {url: url, content: text, title: title}
    source = LeadIntelligence::Conversation.new(payload)
    classification = LeadIntelligence::Classifier.call(source, businesses: [company.key])
    assessment = LeadIntelligence::GeographicAssessment.new.call(source, classification,
      LeadIntelligence::GeographicAssessment.capture(company))
    actual = assessment.decision.fetch('status')
    result = LeadIntelligence::Discovery.ingest(user: user, business: company.key, source: 'Synthetic', payload: payload)
    accepted = %w[primary secondary remote].include?(expected)
    stored = user.lead_intelligence_leads.find_by(source_url: url)
    valid = actual == expected && result == (accepted ? :created : :irrelevant) &&
      stored.present? == accepted && notified.include?(url) == accepted
    counts[:false_acceptance] += 1 if !accepted && (stored || notified.include?(url) || assessment.accepted?)
    counts[:false_rejection] += 1 if accepted && !stored
    category = if accepted
                 :accepted
               elsif %w[excluded outside].include?(expected)
                 :rejected
               else
                 :unresolved
               end
    counts[category] += 1 if valid
    assessment.evidence.each do |item|
      original = source.public_send(item.fetch('field'))
      raise "Invalid evidence offset for #{label}" unless original[item.fetch('offset'), item['excerpt'].length] == item['excerpt']
    end
    failures << label unless valid
    puts "#{valid ? 'PASS' : 'FAIL'} #{label} expected=#{expected} actual=#{actual} intake=#{result} notification=#{notified.include?(url)}"
  end
  puts "MATRIX #{counts.inspect}"
  raise "Admission failures: #{failures.join(', ')}" if failures.any?
  # An interpreter that omits a location cannot supply its own coverage proof.
  source = LeadIntelligence::Conversation.new(url: 'https://example.test/omission',
    content: "#{request} We live in Ghana.")
  interpretation = LeadIntelligence::GeographicInterpretation.new.call(source)
  interpretation.claims.reject! { |claim| claim.dimension == 'residence' }
  guard = LeadIntelligence::GeographicAssessment.new(interpreter: ->(_) { interpretation })
  snapshot = LeadIntelligence::GeographicAssessment::Snapshot.new(revision: 1, settings: local)
  classification = LeadIntelligence::Classifier.call(source, businesses: ['devforge'])
  result = guard.call(source, classification, snapshot)
  raise 'Missing claim accepted' unless result.decision['status'] == 'review' &&
    result.evidence.any? { |item| item['dimension'] == 'unresolved_location' && item['excerpt'] == 'Ghana' }
  interpretation.claims.first.offset = nil
  raise 'Missing offset accepted' unless guard.call(source, classification, snapshot).decision['status'] == 'review'
  puts 'PASS omitted interpretation and invalid evidence offsets fail closed'

  source = LeadIntelligence::Conversation.new(url: 'https://example.test/correction',
    content: "#{request} Delivery to Ghana. Remote is fine.")
  guard = LeadIntelligence::GeographicAssessment.new
  snapshot.settings = domestic
  correction = guard.reviewer_correction(dimension: 'delivery_location',
    place: LeadIntelligence::GeographicLookup.new.recognize('Abuja'), source_url: source.url,
    revision: 1, lead_version: 1, reason: 'Synthetic conflicting interpretation')
  result = guard.call(source, classification, snapshot, correction: correction)
  raise 'Destination overridden' unless result.decision['status'] == 'outside' &&
    result.decision['reviewer_correction'] == correction && result.evidence.any? { |item| item['excerpt'] == 'Ghana' }
  puts 'PASS correction cannot replace an out-of-market delivery destination'
  raise ActiveRecord::Rollback
end

# Force independent changes between assessment and the admission transaction.
LeadIntelligence::ProviderAnalysis.singleton_class.prepend(Module.new do
  def call(*)
    if (barrier = Thread.current[:admission_barrier])
      barrier.first << ActiveRecord::Base.connection.select_value('SELECT pg_backend_pid()')
      raise 'Admission barrier timed out' unless barrier.last.pop(timeout: 20)
    end
    super
  end
end)

def race_admission(workers, intake)
  ready, release = Queue.new, Queue.new
  threads = Array.new(workers) do
    Thread.new do
      Rails.application.executor.wrap do
        Thread.current[:admission_barrier] = [ready, release]
        intake.call
      end
    end
  end
  begin
    pids = Array.new(workers) { ready.pop(timeout: 15) }
    main = ActiveRecord::Base.connection.select_value('SELECT pg_backend_pid()')
    raise 'Expected independent PostgreSQL connections' unless (pids.compact + [main]).uniq.size == workers + 1

    yield if block_given?
  ensure
    workers.times { release << true }
    threads.each { |thread| raise 'Admission worker stuck' unless thread.join(20) }
  end
  threads.map(&:value)
end

begin
  name = "race_#{SecureRandom.hex(6)}"
  owner = User.create!(username: name, email: "#{name}@example.test", password: SecureRandom.hex(24),
    invitation_code: User::INVITATION_CODES.first)
  company = LeadIntelligence::Business.create!(name: "Synthetic #{name}", key: "client_#{SecureRandom.hex(8)}",
    category: 'Synthetic', search_keywords: 'pallet transport')
  company.memberships.create!(user: owner, role: 'owner')
  company.create_geographic_policy!(revision: 1, settings: AdmissionFixtures.policy('ng'))
  feed = owner.lead_intelligence_sources.create!(business: company.key, name: 'Synthetic',
    feed_url: 'https://example.test/feed', enabled: true)
  discovery = LeadIntelligence::Discovery
  intake = lambda do |variant, **options|
    discovery.ingest(user: owner, business: company.key, source: feed.name, feed: feed,
      payload: {url: "https://example.test/#{name}/#{variant}", content: 'We need pallet transport in Abuja.'}, **options)
  end
  before = notified.size
  altered = discovery.capture_policy(user: owner, business: company.key)
  altered.last.settings = domestic
  raise 'Accepted mismatched snapshot' unless intake.call('altered', scan_policy: altered) == :irrelevant
  puts 'PASS same revision with mismatched policy rejected'

  results = race_admission(2, -> { intake.call('same') })
  lead = owner.lead_intelligence_leads.sole
  raise 'Duplicate admission' unless results.sort == [:created, :duplicate] &&
    LeadIntelligence::GeographicDecision.for_lead(lead).count == 1 && notified.drop(before) == [lead.source_url]
  puts 'PASS concurrent intake creates one lead, one decision and one notification hook'

  results = race_admission(1, -> { intake.call('disabled') }) { feed.update!(enabled: false) }
  raise 'Inactive source admitted' unless results == [:irrelevant] &&
    owner.lead_intelligence_leads.count == 1 && notified.size == before + 1
  puts 'PASS source disabled after assessment blocks insertion and notification'
ensure
  owner&.destroy!
  company&.destroy!
end
