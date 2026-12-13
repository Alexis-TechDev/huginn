# Run with Rails runner against the isolated PostgreSQL fixture database.
db = ActiveRecord::Base.connection_db_config
abort 'Use disposable PostgreSQL' unless db.database == 'dfs1b_checks' && db.adapter == 'postgresql' &&
  db.configuration_hash[:host] == 'dfs423-test-pg'

Net::HTTP.prepend(Module.new do
  def start(*)
    raise 'Unexpected outbound HTTP in geographic discovery verification'
  end
end)

module GeographicDiscoveryAnalysisBarrier
  def call(*)
    if (barrier = Thread.current[:geo_discovery_barrier])
      barrier.first << ActiveRecord::Base.connection.select_value('SELECT pg_backend_pid()')
      raise 'Geography race barrier timed out' unless barrier.last.pop(timeout: 15)
    end
    super
  end
end
LeadIntelligence::ProviderAnalysis.singleton_class.prepend(GeographicDiscoveryAnalysisBarrier)

def check(description)
  raise "FAIL #{description}" unless yield

  puts "PASS #{description}"
end

def settings(*targets, matching: 'strict', coverage: 'selected', remote: false, scope: nil, remote_countries: [])
  scope ||= remote ? 'markets' : 'disabled'
  LeadIntelligence::GeographicPolicy.normalize(
    {'coverage' => coverage, 'matching' => matching, 'remote_services' => scope != 'disabled',
     'remote_scope' => scope, 'remote_countries' => remote_countries, 'targets' => targets})
end

def target(id, priority = 'primary', radius: nil)
  {'id' => "offline:#{id}", 'priority' => priority, 'shape' => radius ? 'radius' : 'boundary', 'radius_km' => radius}
end

def evaluate(key, text, policy: nil, metadata: nil)
  business = LeadIntelligence::Business.find_by(key: key) || LeadIntelligence::Business.new(key: key)
  snapshot = policy ? LeadIntelligence::GeographicAssessment::Snapshot.new(revision: 1, settings: policy) :
    LeadIntelligence::GeographicAssessment.capture(business)
  source = LeadIntelligence::Conversation.new(url: 'https://example.test/geographic-fixture', content: text, location: metadata)
  commercial = LeadIntelligence::Classifier.call(source, businesses: [key])
  LeadIntelligence::GeographicAssessment.new.call(source, commercial, snapshot)
end

def verdict(*args, **kwargs)
  evaluate(*args, **kwargs).decision.fetch('status')
end

check('DevForge prioritizes an explicit Nigerian business location') do
  verdict('devforge', 'I need a website. Our business is based in Lagos City.') == 'primary'
end
check('an international remote software request qualifies independently of residence') do
  verdict('devforge', 'I need a custom app. I live in Ghana. Remote is fine.') == 'remote'
end
check('Rivers purchase destination wins over foreign residence') do
  result = evaluate('properties', 'I live in Ghana. I need to buy land in Igwuruta.')
  result.accepted? && result.decision['dimension'] == 'purchase_destination' &&
    result.evidence.any? { |item| item['dimension'] == 'residence' && item.dig('place', 'id') == 'offline:gh' }
end
check('Rivers seller advertisement is not an accepted buyer opportunity') do
  !evaluate('properties', 'Land for sale in Omagwa. Contact me for prices.').accepted?
end
check('administrative exclusion overrides an included ancestor') do
  verdict('properties', 'I need to buy land in Omagwa.', policy: settings(target('ng-rivers'), target('ng-rivers-ikwerre', 'excluded'))) == 'excluded'
end
check('a broad location does not establish that a nested exclusion is clear') do
  verdict('properties', 'I need to buy land in Rivers State.', policy: settings(target('ng-rivers'), target('ng-rivers-ikwerre', 'excluded'))) == 'review'
end
check('explicit secondary market does not become primary') do
  verdict('properties', 'I need to buy land in Aluu.', policy: settings(target('ng-lagos-state'), target('ng-rivers-aluu', 'secondary'))) == 'secondary'
end
check('catalogue radius matches its named center and fails closed for unlocated towns') do
  circle = settings(target('ng-rivers-port-harcourt', radius: 5))
  verdict('properties', 'I need to buy land in Port Harcourt City.', policy: circle) == 'primary' &&
    verdict('properties', 'I need to buy land in Abuja.', policy: circle) == 'outside' &&
    verdict('properties', 'I need to buy land in Igwuruta.', policy: circle) == 'review' &&
    (LeadIntelligence::GeographicAssessment.distance_km([0, 0], [0, 1]) - 111.2).abs < 0.1
end
check('unknown or conflicting purchase statements fail closed') do
  verdict('properties', 'I need to buy land in an unnamed town.') == 'unknown' &&
    verdict('properties', 'I need to buy land in Aluu or in Lagos City.') == 'conflicting'
end
check('manual place entries require catalogue corroboration including context') do
  manual = {'manual' => {'name' => 'Unlisted Town', 'kind' => 'town', 'context' => 'Rivers State'},
            'priority' => 'primary', 'shape' => 'boundary'}
  unverified = verdict('properties', 'I need to buy land in Unlisted Town.', policy: settings(manual))
  known = manual.merge('manual' => manual['manual'].merge('name' => 'Igwuruta'))
  unverified == 'unknown' && verdict('properties', 'I need to buy land in Igwuruta.', policy: settings(known)) == 'primary'
end
check('strict and flexible differ for metadata but flexible never expands the configured market') do
  strict = settings(target('ng'))
  flexible = settings(target('ng'), matching: 'flexible')
  text = 'I need a website.'
  verdict('devforge', text, policy: strict, metadata: 'Lagos City') == 'unknown' &&
    verdict('devforge', text, policy: flexible, metadata: 'Lagos City') == 'primary' &&
    verdict('devforge', text, policy: flexible, metadata: 'Ghana') != 'primary'
end
check('remote-only and global do not accept unknown or excluded locations implicitly') do
  text = 'I need a custom app. I live in Ghana. Remote is fine.'
  verdict('devforge', text, policy: settings(coverage: 'remote')) == 'outside' &&
    verdict('devforge', text, policy: settings(coverage: 'remote', scope: 'worldwide')) == 'remote' &&
    verdict('devforge', text, policy: settings(target('gh', 'excluded'), coverage: 'global', remote: true)) == 'excluded' &&
    verdict('devforge', 'I need a custom app.', policy: settings(coverage: 'global')) == 'unknown'
end
check('service exclusions apply across business, residence and delivery dimensions') do
  policy = settings(target('ng-fct'), target('ng-lagos-state', 'excluded'))
  [
    'I need a website in Abuja. Our company is based in Lagos City.',
    'I need a website in Abuja. I live in Lagos City.',
    'I need a website in Abuja. Delivery to Lagos City.'
  ].all? { |text| verdict('devforge', text, policy: policy) == 'excluded' }
end
check('distinct service and business locations can qualify once both clear exclusions') do
  policy = settings(target('ng-fct'), target('ng-lagos-state', 'excluded'))
  verdict('devforge', 'I need a website in Abuja. Our company is based in Ghana.', policy: policy) == 'primary' &&
    verdict('devforge', 'I need a website in Abuja. Our company is based in an unnamed district.', policy: policy) == 'review'
end
check('property exclusions apply to purchase and property locations, with residence outside their scope') do
  policy = settings(target('ng-rivers'), target('ng-lagos-state', 'excluded'))
  verdict('properties', 'I need to buy land in Aluu. I live in Lagos City.', policy: policy) == 'primary' &&
    verdict('properties', 'I need to buy land in Aluu. The property is located in Lagos City.', policy: policy) == 'excluded'
end
check('remote scope distinguishes approved markets, worldwide, and included countries') do
  text = 'I need a custom app. Our business is based in Ghana. Remote only.'
  local = settings(target('ng'), coverage: 'remote', scope: 'markets')
  worldwide = settings(target('ng'), coverage: 'remote', scope: 'worldwide')
  countries = settings(target('ng-fct'), coverage: 'remote', scope: 'countries', remote_countries: ['offline:ng'])
  verdict('devforge', text, policy: local) == 'outside' &&
    verdict('devforge', text, policy: worldwide) == 'remote' &&
    verdict('devforge', text, policy: countries) == 'outside' &&
    verdict('devforge', text.sub('Ghana', 'Lagos City'), policy: countries) == 'remote' &&
    verdict('devforge', 'I need a website in Lagos City. Remote only.', policy: countries) == 'outside' &&
    verdict('devforge', text.sub('Ghana', 'Abuja') + ' I reside in Ghana.', policy: countries) == 'outside'
end
check('country-only delivery requires an included country and legacy remote consent stays bounded') do
  invalid = begin
    settings(target('ng-lagos-state'), coverage: 'remote', scope: 'countries')
    false
  rescue LeadIntelligence::GeographicPolicy::Invalid
    true
  end
  legacy = settings(target('ng'), coverage: 'remote', scope: 'markets').except('remote_scope')
  invalid && verdict('devforge', 'I need a custom app. I live in Ghana. Remote only.', policy: legacy) == 'outside'
end
check('worldwide remote service requires an eligible explicit destination and clears exclusions') do
  policy = settings(target('ng'), target('ng-lagos-state', 'excluded'), coverage: 'remote', scope: 'worldwide')
  verdict('devforge', 'I need a website in Abuja. I live in Lagos City. Remote only.', policy: policy) == 'excluded' &&
    verdict('devforge', 'I need a website in Ghana. Remote only.', policy: policy) == 'outside' &&
    verdict('devforge', 'I need a website in an unnamed district. Remote only.', policy: policy) == 'review' &&
    verdict('devforge', 'I need a website. Remote only.', policy: policy) == 'review' &&
    verdict('devforge', 'I need a website in Abuja. The project is not fully remote.', policy: policy) == 'outside'
end
check('a named place resolves an explicit claim without independently verifying it') do
  facts = evaluate('devforge', 'I need a website. Our office is located in Abuja.', metadata: 'Ghana').evidence
  facts.any? { |item| item['verification'] == 'explicit_claim' && item['resolution'] == 'catalogue_match' &&
    item['source_url'].end_with?('geographic-fixture') && item['excerpt'] == 'Abuja' && item['observed_at'].present? } &&
    facts.any? { |item| item['verification'] == 'inferred_metadata' && item['provenance'] == 'source_metadata' }
end
check('contradictory, unrecognized, and ambiguous administrative qualifiers stay unresolved') do
  lookup = LeadIntelligence::GeographicLookup.new
  ['Abuja, Lagos State', 'Abuja, unknown district', 'Lagos City, Lagos', 'Port Harcourt, Rivers State',
   'Abuja unknown district', 'Abuja, FCT, Nigeria,'].all? { |phrase| lookup.recognize(phrase).nil? } &&
    lookup.recognize('Port Harcourt').fetch('id') == 'offline:ng-rivers' &&
    lookup.recognize('Lagos City, Lagos State, Nigeria').fetch('id') == 'offline:ng-lagos'
end
check('an audited interpretation cannot dismiss an original applicable exclusion') do
  evaluator = LeadIntelligence::GeographicAssessment.new
  source = LeadIntelligence::Conversation.new(url: 'https://example.test/fixture',
    content: 'I need a website in Lagos City.')
  policy = settings(target('ng-fct'), target('ng-lagos-state', 'excluded'))
  correction = evaluator.reviewer_correction(dimension: 'service_location', place: LeadIntelligence::GeographicLookup.new.find('offline:ng-abuja'),
    source_url: source.url, revision: 1, lead_version: 'fixture-version', reason: 'The request includes a different delivery address.')
  snapshot = LeadIntelligence::GeographicAssessment::Snapshot.new(settings: policy, revision: 1)
  result = evaluator.call(source, {business: 'devforge'}, snapshot, correction: correction)
  result.decision['status'] == 'excluded' && result.decision['reviewer_correction'] == correction &&
    result.evidence.any? { |item| item['excerpt'] == 'Lagos City' && item['provenance'] == 'source_statement' }
end
check('precise coordinate pairs are removed from accepted source text before assessment') do
  source = LeadIntelligence::Conversation.new(url: 'https://example.test/named-market',
    content: 'I need a website. Our business is based in Abuja. 9.123456, 7.123456')
  !source.content.include?('123456') && source.content.include?('Abuja')
end

def synthetic_session(user, password)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! 'localhost:3000'
  browser.get('/users/sign_in')
  token = Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
  browser.post('/users/sign_in', params: {authenticity_token: token, user: {login: user.username, password: password}})
  browser.get('/lead_intelligence')
  [browser, Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']]
end

discovery = LeadIntelligence::Discovery
decisions = LeadIntelligence::GeographicDecision
suffix = SecureRandom.hex(8)
password = SecureRandom.hex(24)
companies = []
users = []
begin
  owner, operator = [false, true].map do |admin|
    username = "geod_#{admin ? 'operator' : 'owner'}_#{suffix}"
    User.create!(username: username, email: "#{username}@example.test", password: password,
      invitation_code: User::INVITATION_CODES.first, admin: admin).tap { |user| users << user }
  end
  companies = %w[one two].map do |name|
    record = LeadIntelligence::Business.create!(name: "Fixture geography #{name} #{suffix}",
      key: "client_#{SecureRandom.hex(8)}", category: 'Synthetic', search_keywords: 'pallet transport')
    record.memberships.create!(user: owner, role: 'owner')
    record.create_geographic_policy!(revision: 1, settings: settings(target('ng')))
    record
  end
  first, second = companies
  url = ->(variant) { "https://example.test/geographic-#{suffix}-#{variant}" }
  ingest = lambda do |company, variant, **extra|
    discovery.ingest(user: owner, source: 'Fixture', business: company.key,
      payload: {url: url.call(variant), content: 'We need pallet transport. Our company is based in Lagos City.'}, **extra)
  end
  check('the same source is independently qualified for two companies and deduplicated within each') do
    ingest.call(first, 'shared') == :created && ingest.call(second, 'shared') == :created &&
      ingest.call(first, 'shared') == :duplicate && owner.lead_intelligence_leads.where(source_url: url.call('shared')).count == 2
  end
  lead = owner.lead_intelligence_leads.find_by!(business: first.key, source_url: url.call('shared'))
  original = decisions.for_lead(lead).sole
  check('discovery persists original location evidence, source URL and revision') do
    original.source_url == lead.source_url && original.policy_revision == 1 &&
      original.evidence.any? { |item| item['excerpt'] == 'Lagos City' && item['source_url'] == lead.source_url &&
        item['observed_at'].present? && item['provenance'] == 'source_statement' }
  end
  admin_session, admin_token = synthetic_session(operator, password)
  check('platform configuration permission does not grant any private lead access') do
    admin_session.get("/workspace/#{first.key}/geography/policy", as: :json)
    config_status = admin_session.response.status
    admin_session.get("/workspace/#{first.key}/leads/#{lead.id}.json")
    lead_status = admin_session.response.status
    admin_session.post("/lead_intelligence/#{lead.id}/correct_geography?business=#{first.key}",
      params: {authenticity_token: admin_token, geographic_review: {version: lead.crm_version,
        place_id: 'offline:gh', dimension: 'business_location', reason: 'Fixture justification for correction.'}})
    config_status == 200 && lead_status == 403 && admin_session.response.status == 404
  end
  browser, token = synthetic_session(owner, password)
  check('geographic ordering and evidence are scoped to the current company') do
    browser.get("/workspace/#{first.key}/leads.json", params: {sort: 'geography'})
    list = JSON.parse(browser.response.body)
    browser.get("/workspace/#{first.key}/leads/#{lead.id}.json")
    detail = JSON.parse(browser.response.body)
    list.fetch('leads').pluck('id') == [lead.id.to_s] &&
      detail.dig('lead', 'geography', 'policy_revision') == 1
  end
  lead.update!(response_draft: 'Fixture human draft', approved_draft: 'Fixture human draft', approved_at: Time.current)
  version = lead.reload.crm_version
  original_outreach = lead.outreach_state.deep_dup
  review = ->(value, reason = 'The fixture business clarified its location.') do
    browser.post("/lead_intelligence/#{lead.id}/correct_geography?business=#{first.key}",
      params: {authenticity_token: token, geographic_review: {version: value,
        place_id: 'offline:ng-abuja', dimension: 'business_location', reason: reason}})
    browser.response.status
  end
  check('corrections append an audit event without changing the original or protected draft state') do
    review.call(version, '') == 422 && review.call(version) == 303 && review.call(version) == 409 &&
      decisions.for_lead(lead).count == 2 &&
      original.reload.evidence.any? { |item| item['excerpt'] == 'Lagos City' } &&
      decisions.for_lead(lead).order(:id).last.actor_id == owner.id &&
      decisions.for_lead(lead).order(:id).last.evidence.map { |fact| fact.except('observed_at') } ==
        original.evidence.map { |fact| fact.except('observed_at') } &&
      decisions.correction(lead).values_at('dimension', 'lead_version', 'reason', 'policy_revision') ==
        ['business_location', version, 'The fixture business clarified its location.', 1] &&
      decisions.correction(lead)['observed_at'].present? &&
      decisions.correction(lead).dig('place', 'id') == 'offline:ng-abuja' &&
      lead.reload.approved_draft == 'Fixture human draft' && lead.response_draft == 'Fixture human draft' &&
      lead.outreach_state == original_outreach && lead.conversation_entries.empty?
  end
  check('an unauthorized feed cannot create a lead') do
    feed = owner.lead_intelligence_sources.create!(business: second.key, name: 'Fixture feed', feed_url: 'https://example.test/feed')
    ingest.call(first, 'cross-feed', feed: feed) == :irrelevant
  end
  check('a feed collected under an older policy revision cannot create a lead') do
    feed = owner.lead_intelligence_sources.create!(business: first.key, name: 'Fixture feed', feed_url: 'https://example.test/feed')
    scanner = LeadIntelligence::FeedScanner
    original_fetch = scanner.method(:fetch)
    scanner.define_singleton_method(:fetch) do |_uri|
      first.with_lock { first.geographic_policy.update!(revision: 2) }
      <<~XML
        <rss version="2.0"><channel><title>Fixture feed</title><description>Fixture</description>
          <link>https://example.test/</link><item><title>We need pallet transport</title>
          <description>Our company is based in Lagos City.</description><link>#{url.call('stale-feed')}</link></item>
        </channel></rss>
      XML
    end
    begin
      scan = scanner.scan!(owner, sources: owner.lead_intelligence_sources.where(id: feed.id)).sole
      scan.scanned == 1 && scan.irrelevant == 1 && scan.created.zero? &&
        !owner.lead_intelligence_leads.exists?(source_url: url.call('stale-feed'))
    ensure
      scanner.define_singleton_method(:fetch, original_fetch)
    end
  end
  changes = {
    'policy revision' => -> { first.with_lock { first.geographic_policy.update!(revision: 3) } },
    'membership revocation' => -> { first.memberships.find_by!(user: owner).destroy! },
    'company deactivation' => -> { first.update!(active: false) }
  }
  changes.each_with_index do |(description, change), index|
    variant = "race-#{index}"
    first.update!(active: true)
    first.memberships.find_or_create_by!(user: owner) { |membership| membership.role = 'owner' }
    ready, release = Queue.new, Queue.new
    main_pid = ActiveRecord::Base.connection.select_value('SELECT pg_backend_pid()')
    thread = Thread.new do
      Rails.application.executor.wrap do
        Thread.current[:geo_discovery_barrier] = [ready, release]
        ingest.call(first, variant)
      end
    end
    begin
      worker_pid = ready.pop(timeout: 15)
      raise 'Discovery did not reach provider analysis on a separate connection' if !worker_pid || worker_pid == main_pid

      change.call
    ensure
      release << true
      raise 'Discovery worker did not finish' unless thread.join(20)
    end
    check("#{description} during discovery rejects stale work without creating a lead or draft") do
      thread.value == :irrelevant && !owner.lead_intelligence_leads.exists?(source_url: url.call(variant))
    end
  end
ensure
  users.each(&:destroy!)
  companies.each(&:destroy!)
end
