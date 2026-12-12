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
  crm = '/workspace/devforge/leads'
  properties_crm = '/workspace/properties/leads'
  assigned = LeadIntelligence::Lead.find_by!(title: 'Visible assigned lead', user: colleague)
  other = reviewer.lead_intelligence_leads.find_by!(business: 'properties')
  detail = ->(lead) do
    browser.get("#{crm}/#{lead.id}.json")
    JSON.parse(browser.response.body).fetch('lead')
  end
  csrf_token = token
  patch = ->(path, version, operation, value, token: csrf_token, extras: {}) do
    browser.patch(path, params: { version: version, operation: operation, edit_value: value }.merge(extras),
      headers: token ? { 'X-CSRF-Token' => token } : {}, as: :json)
    browser.response.status
  end
  browser.get("#{crm}.json", params: { q: 'visible', priority: 'warm', stage: 'new', sort: 'score' })
  listing = JSON.parse(browser.response.body)
  check('CRM scoped search and list allowlist') do
    browser.response.ok? && listing['total'] == 2 &&
      listing['leads'].all? { |row| row.keys.sort == %w[id priority received_at score source status title version] }
  end
  21.times { |i| fixture_lead(reviewer, 'devforge', "Paged test #{i}") }
  browser.get("#{crm}.json", params: { q: 'Paged test', page: 2 })
  listing = JSON.parse(browser.response.body)
  check('server pagination returns second page and total count') { listing['total'] == 21 && listing['leads'].length == 1 }
  browser.get("#{crm}.json", params: { sort: 'unexpected', page: 0 })
  check('invalid list filters rejected') { browser.response.status == 422 }
  browser.get("#{crm}.json", params: { view: 'board' })
  check('board uses canonical Rails stages and bounded cards') do
    columns = JSON.parse(browser.response.body)['columns']
    columns.map { |c| c['key'] } == LeadIntelligence::Lead::PIPELINE.keys &&
      columns.first['total'] == 23 && columns.first['leads'].size == 8
  end
  own_url = "#{crm}/#{own.id}.json"
  legacy_board = lambda do |**filters|
    browser.get('/lead_intelligence', params: { business: 'devforge', section: 'Pipeline', view: 'board' }.merge(filters))
    Nokogiri::HTML(browser.response.body)
  end
  check('legacy nonmatching source shows zero cards and zero in every lane') do
    board = legacy_board.call(source: 'Nonmatching synthetic source')
    badges = board.css('.lane-heading .pill')
    badges.size == LeadIntelligence::Lead::PIPELINE.size &&
      badges.all? { |badge| badge.text.strip == '0' } && board.css('[data-lead-update]').empty?
  end
  check('legacy source, stage, priority and date share the lane and card scope') do
    board = legacy_board.call(source: own.source, stage: 'new', priority: own.priority, from: own.created_at.to_date.iso8601)
    cards = board.css('[data-lead-update]')
    badges = board.css('.lane-heading .pill')
    cards.any? && cards.size == badges.sum { |badge| badge.text.to_i }
  end
  check('legacy board counts canonical and aliased statuses and excludes archived leads') do
    source, stage = own.source, own.status
    own.update!(source: 'Synthetic lane isolation')
    try_status = lambda do |status|
      own.update!(status: status)
      legacy_board.call(source: own.source)
    end
    lane = '#lane-follow_up + .pill'
    canonical = try_status.call('follow_up').at_css(lane)&.text&.strip
    aliased = try_status.call('response_pending').at_css(lane)&.text&.strip
    archived = try_status.call('archived')
    own.update!(source: source, status: stage)
    canonical == '1' && aliased == '1' && archived.css('[data-lead-update]').empty? &&
      archived.css('.lane-heading .pill').all? { |badge| badge.text.strip == '0' }
  end
  before = detail.call(own)
  check('detail preserves original source and evidence') { before['source_url'] == own.source_url && before['evidence'] == own.content }
  browser.get("#{crm}/#{other.id}.json", params: { business: 'properties' })
  check('forged cross-business GET is denied') { browser.response.status == 404 }
  check('forged mutation path denied without membership') do
    patch.call("#{properties_crm}/#{other.id}.json", before['version'], 'stage', 'qualified') == 403
  end
  check('forged mutation record denied in permitted business') do
    patch.call("#{crm}/#{other.id}.json", before['version'], 'stage', 'qualified') == 404
  end
  check('altered mutation body identifiers rejected') do
    patch.call(own_url, before['version'], 'stage', 'qualified', extras: { business: 'properties', id: other.id }) == 422
  end
  check('CRM mutation requires CSRF') { patch.call(own_url, before['version'], 'stage', 'qualified', token: nil) == 422 }
  check('unrecognized transition rejected') { patch.call(own_url, before['version'], 'stage', 'fabricated') == 422 }
  check('authorized transition recorded') { patch.call(own_url, before['version'], 'stage', 'qualified') == 200 }
  check('stale edit conflict leaves first update intact') do
    patch.call(own_url, before['version'], 'stage', 'converted') == 409 && own.reload.status == 'qualified'
  end
  after = detail.call(own)
  check('attributed human note saved as literal text') do
    patch.call(own_url, after['version'], 'note', '<b>Synthetic text</b>') == 200 &&
      detail.call(own)['activity'].first.values_at('kind', 'text', 'by') == ['note', '<b>Synthetic text</b>', reviewer.username]
  end
  after = detail.call(own)
  legacy_path = "/lead_intelligence/#{own.id}?business=devforge"
  browser.get(legacy_path)
  legacy_form = Nokogiri::HTML(browser.response.body).at_css('textarea[name="lead[note]"]').ancestors('form').first
  legacy_version = legacy_form.at_css('input[name="lead[version]"]')['value']
  check('legacy note form submits only its text and version as lead fields') do
    legacy_form.css('[name^="lead["]').map { |field| field['name'] }.sort == %w[lead[note] lead[version]]
  end
  check('offset follow-up stored as UTC with activity') do
    patch.call(own_url, after['version'], 'followup', '2030-07-10T09:30:00+01:00') == 200 &&
      own.reload.next_follow_up_at == Time.utc(2030, 7, 10, 8, 30) &&
      detail.call(own)['activity'].map { |entry| entry['kind'] } == %w[followup note stage]
  end
  scheduled = own.reload.next_follow_up_at
  history = own.review_notes.deep_dup
  browser.patch(legacy_path, params: { authenticity_token: token, lead: {
    version: legacy_version, note: 'Keep this synthetic legacy draft', status: 'new', next_follow_up_at: '' } })
  check('Gate A: stale legacy submission returns 409 with authorized draft recovery') do
    recovered = Nokogiri::HTML(browser.response.body).at_css('textarea[name="lead[note]"]')
    browser.response.status == 409 && recovered&.text&.strip == 'Keep this synthetic legacy draft'
  end
  check('Gate A: stage, follow-up and activity survive the stale request') do
    own.reload.status == 'qualified' && own.next_follow_up_at == scheduled && own.review_notes == history
  end
  browser.patch(legacy_path, params: { authenticity_token: token, lead: { note: 'Missing version' } })
  check('legacy missing version is rejected without activity') { browser.response.status == 422 && own.reload.review_notes == history }
  legacy_version = own.crm_version
  browser.patch(legacy_path, params: { authenticity_token: token, lead: {
    version: legacy_version, note: 'Fresh legacy note', status: 'new', next_follow_up_at: '' } })
  check('legacy note is narrow and invalidates a stale V2 submission') do
    browser.response.redirect? && patch.call(own_url, legacy_version, 'stage', 'converted') == 409 &&
      own.reload.status == 'qualified' && own.next_follow_up_at == scheduled && own.review_notes.size == history.size + 1
  end
  browser.patch(own_url, params: { operation: 'stage', edit_value: 'converted' }, headers: { 'X-CSRF-Token' => token }, as: :json)
  check('V2 missing version does not write') { browser.response.status == 422 && own.reload.status == 'qualified' }
  outreach_path = "/lead_intelligence/#{own.id}/outreach?business=devforge"
  conversation = lambda do |operation, version, body, reference = nil, path: outreach_path|
    browser.post(path, params: { authenticity_token: token, conversation: {
      operation: operation, channel: 'manual', body: body, reference: reference, version: version } })
    browser.response.status
  end
  check('legacy conversation rejects a forged cross-business record') do
    conversation.call('edit', own.reload.crm_version, 'Wrong record',
      path: "/lead_intelligence/#{other.id}/outreach?business=devforge") == 404
  end
  check('legacy conversation rejects missing and malformed version tokens without activity') do
    version = own.reload.crm_version
    [nil, 'malformed'].all? { |bad| conversation.call('edit', bad, 'Invalid draft') == 422 } &&
      own.reload.crm_version == version && !own.conversation_entries.exists?
  end
  check('legacy draft edit advances the version, recovers stale text and writes no false activity') do
    own.update!(response_draft: 'Prior approved draft', approved_draft: 'Prior approved draft', approved_at: Time.current)
    version = own.crm_version
    count = own.conversation_entries.count
    saved = conversation.call('edit', version, 'Current synthetic draft') == 303
    stale = conversation.call('edit', version, 'Stale synthetic draft') == 409
    markup = Nokogiri::HTML(browser.response.body)
    saved && stale && markup.at_css('textarea[name="conversation[body]"]')&.text&.strip == 'Stale synthetic draft' &&
      own.reload.crm_version != version && own.response_draft == 'Current synthetic draft' &&
      own.approved_draft.nil? && own.conversation_entries.count == count + 1
  end
  check('received opt-out applies with a stale CRM version and duplicates are idempotent') do
    version = own.crm_version
    own.update!(updated_at: own.next_crm_timestamp)
    reference = SecureRandom.uuid
    first = conversation.call('inbound', version, 'Please stop', reference) == 303
    current = own.reload.crm_version
    first && own.outreach_state['stopped'] && current != version &&
      conversation.call('inbound', version, 'Please stop', reference) == 303 &&
      own.reload.crm_version == current && own.conversation_entries.where(reference: reference).count == 1
  end
  after = detail.call(own)
  history = own.reload.review_notes.deep_dup
  check('strict timestamp ranges reject normalization without activity') do
    %w[2030-06-20T12:00:60Z 2030-06-20T24:00:00Z 0000-01-01T00:00:00Z 2030-06-20T12:00:00+14:01 2030-06-20T12:00:00+02:60 2030-06-20T12:00:00-00:00].all? do |time|
      patch.call(own_url, after['version'], 'followup', time) == 422
    end && own.reload.review_notes == history
  end
  check('legacy local scheduling rejects clock gaps and repeated times') do
    zone = ActiveSupport::TimeZone['Eastern Time (US & Canada)']
    %w[2030-03-10T02:30 2030-11-03T01:30].all? do |time|
      begin
        LeadIntelligence::CrmFollowup.parse(time, zone: zone)
        false
      rescue ArgumentError
        true
      end
    end
  end
  check('multilingual note uses UTF-8 bytes') do
    patch.call(own_url, after['version'], 'note', '界' * 1334) == 422 && own.reload.review_notes == history &&
      patch.call(own_url, after['version'], 'note', ('界' * 1333) + 'a') == 200
  end
  %w[follow_up response_pending not_interested archived].each do |status|
    fixture_lead(reviewer, 'devforge', "Count #{status}").update!(status: status)
  end
  browser.get("#{crm}.json", params: { view: 'board', q: 'Count ' })
  board = JSON.parse(browser.response.body)
  check('board counts canonical stages and aliases while lead management includes archived records') do
    board['total'] == 3 && board['columns'].sum { |column| column['total'] } == 3 &&
      board['columns'].find { |column| column['key'] == 'follow_up' }['total'] == 2 &&
      board['columns'].find { |column| column['key'] == 'lost' }['total'] == 1 &&
      (browser.get("#{crm}.json", params: { q: 'Count ' }); JSON.parse(browser.response.body)['total'] == 4)
  end
  after = detail.call(own)
  check('invalid calendar date rejected and existing follow-up preserved') do
    patch.call(own_url, after['version'], 'followup', '2030-02-30T09:30:00Z') == 422 &&
      own.reload.next_follow_up_at == Time.utc(2030, 7, 10, 8, 30)
  end
  check('scheduled follow-up can be cleared') do
    patch.call(own_url, after['version'], 'followup', nil) == 200 && own.reload.next_follow_up_at.nil?
  end
  assigned_before = detail.call(assigned)
  check('manager may edit assigned lead without assuming ownership') do
    patch.call("#{crm}/#{assigned.id}.json", assigned_before['version'], 'stage', 'qualified') == 200 &&
      assigned.reload.user_id == colleague.id
  end
  current_membership = devforge.memberships.find_by!(user: reviewer)
  current_membership.update!(role: 'member')
  check('reviewer downgrade denies assigned mutation') do
    patch.call("#{crm}/#{assigned.id}.json", assigned_before['version'], 'stage', 'contacted') == 404
  end
  current_membership.destroy!
  check('revocation denies CRM read and write') do
    browser.get("#{crm}.json")
    browser.response.status == 403 && patch.call(own_url, after['version'], 'note', 'Denied') == 403
  end
  devforge.memberships.create!(user: reviewer, role: 'owner')
  properties.memberships.create!(user: reviewer, role: 'owner')
  {
    'devforge' => 'I need a professional website developer for my business in Port Harcourt.',
    'properties' => 'I need to buy a residential plot of land in Port Harcourt.'
  }.each do |key, text|
    check("#{key} stores source location separately from an inferred location") do
      [nil, 'Rivers State'].all? do |source_location|
        url = "https://example.test/location-#{SecureRandom.hex(8)}"
        result = LeadIntelligence::Discovery.ingest(user: reviewer, business: key, source: 'Fixture',
          payload: { url: url, content: text, location: source_location })
        lead = reviewer.lead_intelligence_leads.find_by!(source_url: url)
        browser.get("/workspace/#{key}/leads/#{lead.id}.json")
        data = JSON.parse(browser.response.body).fetch('lead')
        result == :created && lead.location == source_location && data['recorded_location'] == source_location &&
          data.dig('qualification', 'location') == (source_location || 'Port Harcourt') && data['evidence'] == text
      end
    end
  end
  check('CRM edits did not enqueue external work') { ActiveJob::Base.queue_adapter.enqueued_jobs.empty? }

  browser.post('/users/sign_out', params: { _method: 'delete' })
  check('sign-out rejects missing CSRF token') { browser.response.status == 422 }
  overview(browser)
  check('failed CSRF request preserves the session') { browser.response.ok? }
  browser.post('/users/sign_out', params: { _method: 'delete', authenticity_token: token })
  check('native sign-out accepts Rails CSRF token') { browser.response.redirect? }
  overview(browser)
  check('subsequent data request returns session-expired status') { browser.response.status == 401 }
  browser.get("#{crm}.json")
  check('CRM endpoint rejects a signed-out session') { browser.response.status == 401 }

  raise ActiveRecord::Rollback
end
