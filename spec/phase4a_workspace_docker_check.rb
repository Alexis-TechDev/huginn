abort 'isolated checks only' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test

def session
  ActionDispatch::Integration::Session.new(Rails.application).tap { |browser| browser.host! 'localhost:3000' }
end

def csrf(browser)
  Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]').[]('content')
end

def fixture_lead(owner, business, title, **attributes)
  owner.lead_intelligence_leads.create!(business: business, title: title,
    source: 'Phase 4A fixture', source_url: 'https://example.test/fixture',
    content: 'Synthetic evidence', fingerprint: SecureRandom.hex(16), status: 'new',
    priority: 'warm', score: 65, **attributes)
end

def check(label)
  raise "FAIL #{label}" unless yield
  puts "PASS #{label}"
end

def overview(browser, business = nil)
  browser.get('/workspace/overview.json', params: { business: business }.compact)
  JSON.parse(browser.response.body)
end

ActiveRecord::Base.transaction do
  name = "phase4a_#{SecureRandom.hex(5)}"
  password = SecureRandom.hex(24)
  users = %w[reviewer colleague].map do |role|
    User.create!(username: "#{name}_#{role}", email: "#{name}_#{role}@example.test",
      password: password, invitation_code: User::INVITATION_CODES.first)
  end
  reviewer, colleague = users
  devforge = LeadIntelligence::Business.for_key('devforge')
  properties = LeadIntelligence::Business.for_key('properties')
  reviewer.lead_intelligence_memberships.delete_all
  devforge.memberships.create!(user: reviewer, role: 'owner')
  own = fixture_lead(reviewer, 'devforge', 'Visible owned lead')
  fixture_lead(colleague, 'devforge', 'Visible assigned lead', outreach_state: { 'reviewer_id' => reviewer.id })
  fixture_lead(colleague, 'devforge', 'Hidden unassigned lead')
  fixture_lead(reviewer, 'properties', 'Hidden without membership')

  browser = session
  browser.get('/workspace')
  check('HTML shell requires Devise session') { browser.response.redirect? && browser.response.location.include?('/users/sign_in') }
  overview(browser)
  check('JSON endpoint returns 401 without session') { browser.response.status == 401 }
  browser.get('/users/sign_in')
  browser.post('/users/sign_in', params: { authenticity_token: csrf(browser), user: { login: reviewer.username, password: password } })
  check('existing Devise sign-in succeeds') { browser.response.redirect? }
  browser.get('/workspace')
  token = csrf(browser)
  check('workspace shell enforces a narrow CSP') do
    policy = browser.response.headers['Content-Security-Policy'].to_s
    ["default-src 'none'", "script-src 'self'", "style-src 'self'", "connect-src 'self'",
      "frame-ancestors 'none'", "form-action 'self'", "base-uri 'none'"].all? { |part| policy.include?(part) } &&
      !policy.include?('unsafe-inline') && !policy.include?('unsafe-eval')
  end
  check('authenticated shell includes build links and native fallback') do
    browser.response.ok? && browser.response.body.include?('/dfs-v2/workspace.js') &&
      browser.response.body.include?('Open general CRM')
  end
  snapshot = overview(browser, 'devforge')
  check('DevForge uses owner/assigned access and private cache policy') do
    browser.response.ok? && browser.response.headers['Cache-Control'].include?('no-store') &&
      snapshot['workspaces'].map { |item| item['key'] } == ['devforge'] &&
      snapshot['overview']['total'] == 2 && snapshot['overview']['recent'].map { |lead| lead['title'] }.sort == ['Visible assigned lead', 'Visible owned lead']
  end
  check('serializer exposes only allowlisted lead summary fields') do
    snapshot['overview']['recent'].all? { |lead| lead.keys.sort == %w[path priority score source status title] }
  end
  membership = devforge.memberships.find_by!(user: reviewer)
  membership.update!(role: 'member')
  check('role downgrade removes assigned visibility') do
    overview(browser, 'devforge')['overview']['recent'].map { |row| row['title'] } == ['Visible owned lead']
  end
  membership.update!(role: 'owner')
  devforge.update!(active: false)
  check('inactive workspace denies its current owner') do
    overview(browser, 'devforge')
    browser.response.status == 403
  end
  devforge.update!(active: true)
  denied = overview(browser, 'properties')
  check('cross-business URL is denied even when the user owns a lead there') do
    browser.response.status == 403 && denied == { 'error' => 'workspace_forbidden' }
  end
  properties.memberships.create!(user: reviewer, role: 'owner')
  snapshot = overview(browser, 'properties')
  check('Properties data appears only with membership and excludes DevForge') do
    browser.response.ok? && snapshot['selected'] == 'properties' &&
      snapshot['overview']['recent'].map { |lead| lead['title'] } == ['Hidden without membership']
  end
  properties.memberships.where(user: reviewer).delete_all
  check('revoked membership is denied on the next data request') do
    overview(browser, 'properties')
    browser.response.status == 403
  end
  reviewer.lead_intelligence_memberships.where(business: devforge).delete_all
  check('account without memberships receives an empty workspace list') do
    snapshot = overview(browser)
    browser.response.ok? && snapshot['workspaces'].empty? && snapshot['selected'].nil? && snapshot['overview'].nil?
  end
  devforge.memberships.create!(user: reviewer, role: 'owner')
  %w[js css].each do |extension|
    browser.get("/dfs-v2/workspace.#{extension}")
    raise "Workspace static asset missing: #{extension}" unless browser.response.ok? && browser.response.body.bytesize > 100
  end
  puts 'PASS Rails serves the compiled workspace assets'
  %W[/ /lead_intelligence /lead_intelligence/#{own.id} /lead_intelligence?section=Approvals /agents /scenarios /events].each do |path|
    browser.get(path)
    raise "Failed existing Rails navigation #{path}" unless browser.response.ok?
  end
  puts 'PASS existing home, CRM, lead detail, approvals, Agents, Scenarios and Events'
  browser.post('/users/sign_out', params: { _method: 'delete' })
  check('sign-out rejects missing CSRF token') { browser.response.status == 422 }
  overview(browser)
  check('failed CSRF request preserves the session') { browser.response.ok? }
  browser.post('/users/sign_out', params: { _method: 'delete', authenticity_token: token })
  check('native sign-out accepts Rails CSRF token') { browser.response.redirect? }
  overview(browser)
  check('subsequent data request returns session-expired status') { browser.response.status == 401 }

  raise ActiveRecord::Rollback
end
