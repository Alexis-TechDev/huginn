# Rails request and two-connection checks. Only synthetic rows are created.
db = ActiveRecord::Base.connection_db_config
abort 'Use disposable PostgreSQL' unless db.database == 'dfs1b_checks' && db.adapter == 'postgresql'

Net::HTTP.prepend(Module.new do
  def start(*)
    raise 'Unexpected outbound HTTP in geographic verification'
  end
end)

def assert_geo(description)
  raise "FAIL #{description}" unless yield
  puts "PASS #{description}"
end

def csrf(browser)
  Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
end

def session_for(user, password)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! 'localhost:3000'
  browser.get('/users/sign_in')
  browser.post('/users/sign_in', params: {authenticity_token: csrf(browser), user: {login: user.username, password: password}})
  raise 'Synthetic sign-in failed' unless browser.response.redirect?

  browser
end

def target(id, priority = 'primary', shape = 'boundary', radius = nil)
  {id: id, priority: priority, shape: shape, radius_km: radius}
end

def save(browser, path, token, revision, targets:, coverage: 'selected', matching: 'strict', **extra)
  browser.patch("#{path}/policy", params: {
    geographic_policy: {revision: revision, coverage: coverage, matching: matching, remote_services: false, targets: targets}.merge(extra)
  }, headers: {'X-CSRF-Token' => token}, as: :json)
  browser.response.status
end

lookup = LeadIntelligence::GeographicLookup
policy = LeadIntelligence::GeographicPolicy
companies = []
users = []
password = SecureRandom.hex(24)
begin
  %w[operator manager outsider].each do |role|
    suffix = SecureRandom.hex(6)
    users << User.create!(username: "geo_#{role}_#{suffix}", email: "geo-#{suffix}@example.test",
      password: password, invitation_code: User::INVITATION_CODES.first, admin: role == 'operator')
  end
  operator, manager, outsider = users
  onboarding = session_for(operator, password)
  onboarding.get('/admin/companies/new')
  token = csrf(onboarding)
  name = "Geography fixture #{SecureRandom.hex(6)}"
  original_provider = lookup.method(:provider)
  fail_provider = Object.new
  def fail_provider.search(_query)
    sleep 2
  end
  def fail_provider.reference_points
    raise IOError
  end
  lookup.define_singleton_method(:provider) { fail_provider }
  begin
    onboarding.post('/admin/companies', params: {authenticity_token: token, configure_geography: '1',
      company: {name: name, category: 'Synthetic', search_keywords: 'fixture'}})
    company = LeadIntelligence::Business.find_by!(name: name)
    companies << company
    path = "/workspace/#{company.key}/geography"
    assert_geo('company onboarding opens geography even during a provider outage') do
      onboarding.response.redirect? && URI.parse(onboarding.response.location).path == path && company.memberships.exists?(user: operator)
    end
    onboarding.get("#{path}/places", params: {geo_query: 'Lagos'}, as: :json)
    assert_geo('provider deadline returns a controlled unavailable response') { onboarding.response.status == 503 }
    onboarding.get("#{path}/policy", as: :json)
    assert_geo('the authorized policy remains readable when reference points are unavailable') do
      onboarding.response.status == 200 && JSON.parse(onboarding.response.body)['reference_points'] == []
    end
  ensure
    lookup.define_singleton_method(:provider, original_provider)
  end

  company.memberships.create!(user: manager, role: 'admin')
  company.memberships.create!(user: outsider, role: 'member')
  second = LeadIntelligence::Business.create!(key: "client_#{SecureRandom.hex(8)}", name: 'Separate geography fixture',
    category: 'Synthetic', search_keywords: 'fixture')
  companies << second
  second.memberships.create!(user: outsider, role: 'owner')
  browser = session_for(manager, password)
  other = session_for(outsider, password)
  other.get("/workspace/#{second.key}/geography")
  other_token = csrf(other)
  browser.get(path)
  token = csrf(browser)
  assert_geo('manager can open the same-origin setup with browser geolocation permission') do
    browser.response.status == 200 && browser.response.headers['Permissions-Policy'] == 'geolocation=(self)' &&
      browser.response.headers['Cache-Control'] == 'no-store'
  end
  ['policy', 'places?geo_query=Lagos', 'nearby?place_id=offline:ng-rivers'].each do |endpoint|
    other.get("#{path}/#{endpoint}", as: :json)
    raise 'Unauthorized company data or lookup returned' unless other.response.status == 403
  end
  assert_geo('member and cross-company owner cannot read or change another policy') do
    save(other, path, other_token, 0, targets: [target('offline:ng')]) == 403 && !company.geographic_policy
  end
  browser.patch("#{path}/policy", params: {geographic_policy: {}}, as: :json)
  assert_geo('geographic writes require CSRF') { browser.response.status == 422 }

  browser.get("#{path}/places", params: {geo_query: 'Lagos'}, as: :json)
  lagos = JSON.parse(browser.response.body).fetch('places')
  assert_geo('ambiguous place names return distinct canonical records and types') do
    lagos.pluck('kind').sort == %w[city state] && lagos.pluck('id').uniq.size == 2 &&
      lagos.all? { |place| place['label'].include?('Nigeria') }
  end
  browser.get("#{path}/places", params: {geo_query: 'Port-Harcourt'}, as: :json)
  assert_geo('alternate spelling finds the city and LGA without guessing') do
    JSON.parse(browser.response.body).fetch('places').pluck('kind').sort == %w[city lga]
  end
  browser.get("#{path}/nearby", params: {place_id: 'offline:ng-rivers-ikwerre'}, as: :json)
  inside = JSON.parse(browser.response.body).fetch('places')
  browser.get("#{path}/nearby", params: {place_id: 'offline:ng-rivers-port-harcourt'}, as: :json)
  outside = JSON.parse(browser.response.body).fetch('places')
  assert_geo('hierarchy and nearby recommendations are distinguished and do not persist targets') do
    inside.any? { |place| place['name'] == 'Igwuruta' && place['relation'] == 'within' } &&
      outside.any? { |place| place['name'] == 'Rukpokwu' && place['relation'] == 'nearby_outside' } && !company.geographic_policy
  end
  assert_geo('fabricated references and out-of-range radii are rejected') do
    save(browser, path, token, 0, targets: [target('offline:invented')]) == 422 &&
      save(browser, path, token, 0, targets: [target('offline:ng-lagos', 'primary', 'radius', 251)]) == 422
  end
  assert_geo('arbitrary endpoints and device coordinates are rejected by policy validation') do
    save(browser, path, token, 0, targets: [target('offline:ng')], endpoint: 'https://example.test') == 422 &&
      save(browser, path, token, 0, targets: [target('offline:ng').merge(latitude: 1.23)]) == 422
  end

  targets = [
    target('offline:ng'),
    target('offline:ng-rivers', 'excluded'),
    target('offline:ng-lagos', 'secondary', 'radius', 50),
    {manual: {name: 'Fixture district', context: 'Lagos State, Nigeria', kind: 'community'},
     priority: 'secondary', shape: 'boundary', radius_km: nil}
  ]
  assert_geo('nationwide policy with multiple rules, radius and manual area saves atomically') do
    save(browser, path, token, 0, targets: targets, coverage: 'nationwide') == 422 &&
      save(browser, path, token, 0, targets: targets.first(3), coverage: 'nationwide') == 200 &&
      policy.find_by!(business: company).events.sole.actor_id == manager.id
  end
  current = policy.find_by!(business: company)
  assert_geo('administrative exclusions override ancestor inclusion') do
    policy.boundary_priority(current.settings, lookup.new.find('offline:ng-rivers-igwuruta')) == 'excluded' &&
      policy.boundary_priority(current.settings, lookup.new.find('offline:ng-abuja')) == 'primary'
  end
  assert_geo('international settings retain explicit manual provenance and a new version') do
    targets.insert(3, target('offline:gh', 'secondary'))
    save(browser, path, token, 1, targets: targets, coverage: 'international', matching: 'flexible') == 200 &&
      current.reload.revision == 2 && current.events.order(:revision).pluck(:revision) == [1, 2] &&
      current.settings['targets'].last['place'].values_at('provenance', 'parents') == ['manual', []]
  end
  assert_geo('identical authorized saves are idempotent') do
    save(browser, path, token, 2, targets: targets, coverage: 'international', matching: 'flexible') == 200 && current.reload.revision == 2
  end

  ready, release = Queue.new, Queue.new
  competing = %w[global remote].map do |mode|
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        session = session_for(manager, password)
        session.get(path)
        their_token = csrf(session)
        ready << true
        raise 'Concurrent edit barrier timed out' unless release.pop(timeout: 10)
        save(session, path, their_token, 2, targets: [], coverage: mode)
      end
    end
  end
  begin
    2.times { raise 'Concurrent editors not ready' unless ready.pop(timeout: 15) }
  ensure
    2.times { release << true }
    competing.each { |thread| thread.join(12) || raise('Concurrent editors did not complete') }
  end
  assert_geo('two database sessions serialize a policy edit and return 409 to the stale editor') do
    competing.map(&:value).sort == [200, 409] && current.reload.revision == 3 && current.events.size == 3
  end

  company.memberships.find_by!(user: manager).destroy!
  browser.get("#{path}/policy", as: :json)
  assert_geo('an existing session loses read and write access after membership revocation') do
    browser.response.status == 403 && save(browser, path, token, 3, targets: [], coverage: 'global') == 403
  end
  company.update!(active: false)
  onboarding.get("#{path}/policy", as: :json)
  assert_geo('inactive companies deny even an operator session') { onboarding.response.status == 403 }
  assert_geo('built-in defaults preserve Nigeria, remote services and Rivers State priorities without database backfill') do
    policy.default_for('devforge').values_at('coverage', 'remote_services') == ['international', true] &&
      policy.default_for('properties')['targets'].pluck('place').pluck('id') == %w[offline:ng-rivers offline:ng-rivers-port-harcourt] &&
      !policy.exists?(business_id: LeadIntelligence::Business.where(key: %w[devforge properties]))
  end
  45.times { other.get("/workspace/#{second.key}/geography/places", params: {geo_query: 'Lagos'}, as: :json) }
  other.get("/workspace/#{second.key}/geography/nearby", params: {place_id: 'offline:ng'}, as: :json)
  assert_geo('lookup throttling is shared across search and nearby without blocking an authorized save') do
    other.response.status == 429 &&
      save(other, "/workspace/#{second.key}/geography", other_token, 0, targets: [target('offline:ng')]) == 200
  end
ensure
  companies.each { |item| item.reload.destroy! }
  users.each(&:destroy!)
end
