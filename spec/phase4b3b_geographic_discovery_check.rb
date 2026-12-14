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

# Separate evaluator and shared-intake expectations. All text and places here are synthetic.
nigeria_with_exclusion = settings(target('ng'), target('gh', 'excluded'))
rivers_only = settings(target('ng-rivers'))
global_remote = settings(target('ng'), coverage: 'remote', scope: 'worldwide')
nigerian_remote = settings(target('ng'), coverage: 'remote', scope: 'countries', remote_countries: ['offline:ng'])
semantic_cases = [
  ['adverb in residence', nigeria_with_exclusion, 'devforge', 'We need a website in Abuja. We currently live in Ghana.', 'excluded'],
  ['adverb between copula and location', nigeria_with_exclusion, 'devforge', 'We need a website in Abuja. Our office is temporarily based in Ghana.', 'excluded'],
  ['business purpose still checks explicit service', nigeria_with_exclusion, 'devforge',
   'We need a website in Ghana for our business in Abuja.', 'excluded'],
  ['present residence', nigeria_with_exclusion, 'devforge', 'I need a website. I presently reside in Abuja.', 'primary'],
  ['historic residence', nigeria_with_exclusion, 'devforge', 'I need a website in Abuja. I previously lived in Ghana.', 'primary'],
  ['third-party residence', nigeria_with_exclusion, 'devforge', 'I need a website in Abuja. My family lives in Ghana.', 'primary'],
  ['unlisted residence', nigeria_with_exclusion, 'devforge', 'I need a website in Abuja. I currently live in an unlisted district.', 'review'],
  ['family reference versus property', rivers_only, 'properties', 'I need to buy land near my family in Aluu. The property is located in Ghana.', 'outside'],
  ['source buyer residence separate from market', rivers_only, 'properties', 'I presently live in Ghana. I need to buy land in Aluu.', 'primary'],
  ['cross-dimension property conflict', rivers_only, 'properties', 'I need to buy land in Aluu. The property is in Ghana.', 'conflicting'],
  ['property place hierarchy', rivers_only, 'properties', 'I need to buy land in Rivers State. The property is located in Aluu.', 'primary'],
  ['unknown property qualifier', rivers_only, 'properties', 'I need to buy land in Aluu, Rivers State, Unlisted County.', 'unknown'],
  ['remote rejected', global_remote, 'devforge', 'I need a custom app. We are not open to remote work.', 'outside'],
  ['remote question', global_remote, 'devforge', 'I need a custom app. Is remote work possible?', 'outside'],
  ['conditional remote', global_remote, 'devforge', 'I need a custom app. Remote is fine only if we can agree on travel.', 'outside'],
  ['hypothetical remote', global_remote, 'devforge', 'I need a custom app. Perhaps remote work would be fine.', 'outside'],
  ['remote discussed', global_remote, 'devforge', 'I need a custom app. We have discussed remote work.', 'outside'],
  ['conflicting delivery modes', global_remote, 'devforge', 'I need a custom app. Fully remote. In-person only.', 'conflicting'],
  ['express remote permission', global_remote, 'devforge', 'I need a custom app. We are open to remote work.', 'remote'],
  ['reference cannot supply remote country', nigerian_remote, 'devforge', 'I need a website like the one in Abuja. Remote only.', 'review'],
  ['third party cannot supply remote country', nigerian_remote, 'devforge', 'I need a website. My client lives in Abuja. Remote is fine.', 'review'],
  ['current business supports country', nigerian_remote, 'devforge', 'I need a website. Our business is presently in Abuja. Remote is fine.', 'remote'],
  ['remote cannot override destination limits', nigerian_remote, 'devforge', 'I need a website in Ghana. We are based in Abuja. Remote only.', 'outside'],
  ['negated service destination', settings(target('ng')), 'devforge', 'I need a website, but not in Abuja.', 'unknown'],
  ['conditional service destination', nigeria_with_exclusion, 'devforge', 'I need a website in Abuja. Delivery to Ghana if agreed.', 'review']
]
false_acceptances = false_rejections = 0
failures = []
accepted = %w[primary secondary remote]
semantic_cases.each do |name, policy, key, source, expected|
  actual = verdict(key, source, policy: policy)
  false_acceptances += 1 if accepted.include?(actual) && !accepted.include?(expected)
  false_rejections += 1 if !accepted.include?(actual) && accepted.include?(expected)
  failures << "#{name} expected #{expected}, got #{actual}" if actual != expected
end
puts "SEMANTIC cases=#{semantic_cases.size} false_acceptances=#{false_acceptances} false_rejections=#{false_rejections}"
check("semantic matrix: #{failures.empty? ? 'decisions match' : failures.join(', ')}") { failures.empty? }

lookup = LeadIntelligence::GeographicLookup::Catalogue.new
{
  'Aluu, Rivers State, Nigeria' => 'offline:ng-rivers-aluu',
  'Aluu, Ghana' => nil, 'Aluu, Rivers State, Unknown County' => nil,
  'Aluu, Abuja, Nigeria' => nil, 'Aluu unlisted zone' => nil,
  'Port Harcourt' => 'offline:ng-rivers', 'Lagos' => 'offline:ng-lagos-state'
}.each do |phrase, expected|
  check("catalogue resolution: #{phrase}") { lookup.recognize(phrase)&.fetch('id') == expected }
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
  check('correction validation and version enforcement') do
    statuses = [review.call(version, ''), review.call(version), review.call(version)]
    raise "Correction statuses: #{statuses.inspect}" unless statuses == [422, 303, 409]

    true
  end
  check('corrections preserve original evidence exactly') do
    current = decisions.for_lead(lead).order(:id).last.evidence
    expected = original.evidence
    raise "Evidence changed: #{current.inspect} vs #{expected.inspect}" unless current == expected

    true
  end
  check('corrections append an audit event without changing the original or protected draft state') do
    decisions.for_lead(lead).count == 2 &&
      original.reload.evidence.any? { |item| item['excerpt'] == 'Lagos City' } &&
      decisions.for_lead(lead).order(:id).last.actor_id == owner.id &&
      decisions.corrections(lead).sole.values_at('dimension', 'lead_version', 'reason', 'policy_revision') ==
        ['business_location', version, 'The fixture business clarified its location.', 1] &&
      decisions.corrections(lead).sole['observed_at'].present? &&
      decisions.corrections(lead).sole.dig('place', 'id') == 'offline:ng-abuja' &&
      lead.reload.approved_draft == 'Fixture human draft' && lead.response_draft == 'Fixture human draft' &&
      lead.outreach_state == original_outreach && lead.conversation_entries.empty?
  end
  # Verify the intake transaction and its side-effect boundary, not just the evaluator.
  first.with_lock { first.geographic_policy.update!(revision: 2, settings: nigeria_with_exclusion) }
  notifications = []
  monitor = Module.new do
    define_method(:notify!) do |candidate|
      notifications << candidate.source_url
    end
  end
  LeadIntelligence::Processor.singleton_class.prepend(monitor)
  candidates = {
    excluded: ['We need pallet transport in Abuja. We currently live in Ghana.', :irrelevant],
    unresolved: ['We need pallet transport in Abuja. Our business is based in an unlisted area.', :irrelevant],
    negated: ['We need pallet transport, but not in Abuja.', :irrelevant],
    approved: ['We need pallet transport in Abuja. Our office is currently based in Abuja.', :created]
  }
  candidates.each do |name, (content, expected)|
    uri = url.call("admission-#{name}")
    result = discovery.ingest(user: owner, source: 'Fixture', business: first.key, payload: {url: uri, content: content})
    check("shared discovery persistence for #{name}") do
      row = owner.lead_intelligence_leads.find_by(source_url: uri)
      result == expected && row.present? == (expected == :created) &&
        notifications.include?(uri) == (expected == :created)
    end
  end

  published_at = 3.days.ago.change(usec: 0)
  source = url.call('cumulative')
  check('multi-dimension lead enters through shared discovery') do
    discovery.ingest(user: owner, source: 'Fixture', business: second.key, payload: {url: source, published_at: published_at,
      content: 'We need pallet transport. Our office is based in Abuja. I live in Lagos City.'}) == :created
  end
  cumulative = owner.lead_intelligence_leads.find_by!(source_url: source)
  cumulative.update!(response_draft: 'Protected fixture draft', approved_draft: 'Protected fixture draft',
    approved_at: Time.current, outreach_state: cumulative.outreach_state.merge('human_controlled' => true))
  history = decisions.for_lead(cumulative)
  first_decision = history.sole
  historical_evidence = first_decision.evidence.deep_dup
  correct_dimension = lambda do |dimension, place|
    browser.post("/lead_intelligence/#{cumulative.id}/correct_geography?business=#{second.key}",
      params: {authenticity_token: token, geographic_review: {version: cumulative.reload.crm_version,
        place_id: place, dimension: dimension, reason: 'Synthetic source interpretation.'}})
    browser.response.status
  end
  check('the second dimension does not erase the first geographic interpretation') do
    correct_dimension.call('business_location', 'offline:gh') == 303 &&
      decisions.summary(cumulative)['status'] == 'outside' &&
      correct_dimension.call('residence', 'offline:ng-rivers-aluu') == 303 &&
      decisions.summary(cumulative)['status'] == 'outside' &&
      decisions.corrections(cumulative).pluck('dimension').sort == %w[business_location residence]
  end
  check('Re-analyze applies both dimensions and keeps evidence times and protected state') do
    browser.post("/lead_intelligence/#{cumulative.id}/analyze?business=#{second.key}",
      params: {authenticity_token: token, version: cumulative.reload.crm_version})
    assessment = history.order(:id).last
    browser.response.status == 303 && assessment.decision['status'] == 'outside' &&
      assessment.decision['reviewer_interpretations'].size == 2 && assessment.evidence == historical_evidence &&
      assessment.evidence.all? { |item| item['source_published_at'] == published_at.iso8601(6) } &&
      assessment.decision['assessed_at'] != first_decision.decision['assessed_at'] &&
      first_decision.reload.evidence == historical_evidence &&
      cumulative.reload.response_draft == 'Protected fixture draft' && cumulative.approved_draft == cumulative.response_draft &&
      cumulative.outreach_state['human_controlled'] && cumulative.conversation_entries.empty?
  end
  check('later changes supersede only the same dimension and retain historical decisions') do
    prior = decisions.corrections(cumulative).find { |item| item['dimension'] == 'business_location' }
    correct_dimension.call('business_location', 'offline:ng-abuja') == 303 &&
      decisions.corrections(cumulative).size == 2 &&
      decisions.corrections(cumulative).find { |item| item['dimension'] == 'business_location' }['supersedes_decision_id'] == prior['decision_id'] &&
      history.find(prior['decision_id']).decision['status'] == 'outside' &&
      decisions.summary(cumulative)['status'] == 'primary'
  end
  check('an unaudited historical qualification appears as review without rewriting history') do
    legacy = history.create!(origin: 'reviewer', actor_id: owner.id, policy_revision: 1, source_url: source,
      decision: {'status' => 'primary'}, evidence: [
        {'provenance' => 'source_statement', 'dimension' => 'business_location', 'excerpt' => 'Ghana',
         'verification' => 'verified', 'superseded' => true},
        {'provenance' => 'reviewer', 'dimension' => 'business_location', 'verification' => 'verified'}
      ])
    before = legacy.attributes.deep_dup
    browser.get("/workspace/#{second.key}/leads/#{cumulative.id}.json")
    geography = JSON.parse(browser.response.body).dig('lead', 'geography')
    geography.values_at('status', 'historical_status') == %w[review primary] &&
      geography['reviewer_interpretations'].empty? && legacy.reload.attributes == before &&
      decisions.corrections(cumulative).size == 2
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
      first.with_lock { first.geographic_policy.update!(revision: 3) }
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
    'policy revision' => -> { first.with_lock { first.geographic_policy.update!(revision: 4) } },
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
