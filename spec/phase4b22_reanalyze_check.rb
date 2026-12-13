abort 'isolated PostgreSQL checks only' unless
  ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks' &&
    ActiveRecord::Base.connection_db_config.adapter == 'postgresql'

ActiveJob::Base.queue_adapter = :test

class SyntheticReanalysisProvider
  def options
    { 'base_url' => 'http://127.0.0.1:11434' }
  end

  def id
    1
  end

  def chat_completion(messages:)
    raise 'Provider ran under a database transaction' if ActiveRecord::Base.connection.transaction_open?

    Thread.current[:reanalysis_calls] = Thread.current[:reanalysis_calls].to_i + 1
    if (barrier = Thread.current[:reanalysis_barrier])
      ready, resume = barrier
      ready << true
      raise 'Provider fixture timed out' unless resume.pop(timeout: 20)
    end
    return if Thread.current[:reanalysis_failure]

    { 'choices' => [{ 'message' => { 'content' => {
      score: 75, reason: 'Synthetic assessment', draft: 'Synthetic replacement draft'
    }.to_json } }] }
  end
end

LeadIntelligence::AiManagement.define_method(:analyze!) do |conversation, classification|
  LeadIntelligence::ProviderAnalysis.call(conversation, classification, [SyntheticReanalysisProvider.new], fallback: false)
end
LeadIntelligence::Processor.define_singleton_method(:notify!) do |lead|
  lead.update!(alert_status: { 'email' => 'sent' }, notified_at: Time.current)
end

def check(label)
  raise "FAIL #{label}" unless yield

  puts "PASS #{label}"
end

def analysis_request(user, password, lead, version, business: lead.business)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! 'localhost:3000'
  browser.get('/users/sign_in')
  token = Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
  browser.post('/users/sign_in', params: { authenticity_token: token, user: { login: user.username, password: password } })
  browser.get('/lead_intelligence')
  token = Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
  browser.post("/lead_intelligence/#{lead.id}/analyze.json?business=#{business}",
    params: { version: version }, headers: { 'X-CSRF-Token' => token }, as: :json)
  [browser.response.status, browser.response.body]
end

def pending_analysis(user, password, lead, version)
  ready = Queue.new
  resume = Queue.new
  request = Thread.new do
    Rails.application.executor.wrap do
      Thread.current[:reanalysis_barrier] = [ready, resume]
      analysis_request(user, password, lead, version)
    end
  end
  unless ready.pop(timeout: 20)
    resume << true
    request.join
    raise "Request did not reach the mock provider (#{request.value.first})"
  end
  [request, resume]
end

def finish_analysis(pending)
  request, resume = pending
  resume << true
  request.value
end

business = LeadIntelligence::Business.for_key('devforge')
gateway = LeadIntelligence::CommunicationGateway
password = SecureRandom.hex(24)
users = []
lead = nil
discovered_source = "https://example.test/discovery-#{SecureRandom.hex(8)}"
enriched_source = "https://example.test/discovery-#{SecureRandom.hex(8)}"
revoked_source = "https://example.test/discovery-#{SecureRandom.hex(8)}"
uncommitted_source = "https://example.test/discovery-#{SecureRandom.hex(8)}"

begin
  %w[owner reviewer].each do |role|
    username = "reanalyze_#{role}_#{SecureRandom.hex(5)}"
    users << User.create!(username: username, email: "#{username}@example.test", password: password,
      invitation_code: User::INVITATION_CODES.first)
  end
  owner, reviewer = users
  owner_membership = business.memberships.create!(user: owner, role: 'owner')
  reviewer_membership = business.memberships.create!(user: reviewer, role: 'admin')
  lead = owner.lead_intelligence_leads.create!(business: business.key, source: 'Synthetic',
    source_url: 'https://example.test/reanalysis', title: 'Synthetic website request',
    content: 'I need a website. Our company is based in Lagos City.', fingerprint: SecureRandom.hex(16),
    score: 55, priority: 'warm', status: 'new', response_draft: 'Original synthetic draft',
    approved_draft: 'Original synthetic draft', approved_at: Time.current,
    analysis_details: { 'facebook' => { 'type' => 'post', 'post_url' => 'https://example.test/original' } },
    outreach_state: { 'reviewer_id' => reviewer.id, 'consent_entry_id' => 101 })
  ActiveJob::Base.queue_adapter.enqueued_jobs.clear

  approve_intent = lambda do
    intent = gateway.propose!(actor: owner, business: business.key, lead_id: lead.id,
      key: "synthetic-analysis-#{SecureRandom.hex(8)}", recipient: 'recipient@example.test',
      subject: 'Synthetic draft', content: lead.response_draft)
    gateway.approve!(actor: owner, business: business.key, id: intent.id, digest: intent.digest, revision: intent.revision)
  end

  version = lead.crm_version
  check('missing and malformed versions fail before the provider starts') do
    [nil, 'malformed', ['nested']].all? { |token| analysis_request(owner, password, lead, token).first == 422 } &&
      Thread.current[:reanalysis_calls].nil? && lead.reload.crm_version == version
  end
  check('analyze denies a forged business and preserves owner-only permissions') do
    forged = analysis_request(owner, password, lead, version, business: 'properties')
    assigned = analysis_request(reviewer, password, lead, version)
    reviewer_membership.update!(role: 'member')
    downgraded = analysis_request(reviewer, password, lead, version)
    reviewer_membership.update!(role: 'admin')
    [forged, assigned, downgraded].all? { |status, body| status == 404 && !body.include?(lead.content) } &&
      Thread.current[:reanalysis_calls].nil?
  end

  intent = approve_intent.call
  check('authorized analysis preserves evidence and consent and cancels the obsolete approval atomically') do
    source = lead.attributes.slice('source', 'source_url', 'title', 'content', 'location')
    state = lead.outreach_state.deep_dup
    provenance = lead.analysis_details.fetch('facebook')
    analysis_request(owner, password, lead, version).first == 303 &&
      lead.reload.response_draft == 'Synthetic replacement draft' && lead.crm_version != version &&
      lead.approved_draft.nil? && lead.approved_at.nil? &&
      lead.attributes.slice(*source.keys) == source && lead.outreach_state == state &&
      lead.analysis_details['facebook'] == provenance &&
      lead.review_notes.last.values_at('kind', 'actor_id') == ['analysis', owner.id] &&
      intent.reload.status == 'canceled' && gateway::Outbox.find_by!(intent_id: intent.id).status == 'canceled'
  end

  pending = pending_analysis(owner, password, lead, lead.crm_version)
  begin
    LeadIntelligence::Outreach.record!(lead, operation: 'edit', channel: 'manual', body: 'Newer human draft')
    lead.update!(approved_draft: lead.response_draft, approved_at: Time.current)
    intent = approve_intent.call
  ensure
    stale = finish_analysis(pending)
  end
  check('stale analysis preserves a newer human draft, its approved intent and activity') do
    stale.first == 409 && lead.reload.response_draft == 'Newer human draft' &&
      lead.approved_draft == lead.response_draft && intent.reload.status == 'queued' && lead.review_notes.size == 1
  end

  version = lead.crm_version
  first = pending_analysis(owner, password, lead, version)
  begin
    second = pending_analysis(owner, password, lead, version)
  ensure
    first_status = finish_analysis(first).first
    second_status = finish_analysis(second).first if second
  end
  check('competing Re-analyze requests have one winner and one conflict') do
    [first_status, second_status] == [303, 409] && lead.reload.review_notes.size == 2
  end

  lead.update!(approved_draft: lead.response_draft, approved_at: Time.current)
  intent = approve_intent.call
  check('a matching analysis draft preserves its approval and pending intent') do
    approved_at = lead.reload.approved_at
    analysis_request(owner, password, lead, lead.crm_version).first == 303 &&
      lead.reload.approved_draft == 'Synthetic replacement draft' && lead.approved_at == approved_at &&
      intent.reload.status == 'queued'
  end

  {
    'membership revocation' => [404, -> { owner_membership.destroy! }],
    'reviewer reassignment' => [409, -> { lead.update!(outreach_state: lead.outreach_state.merge('reviewer_id' => owner.id)) }],
    'human takeover' => [409, -> { LeadIntelligence::Outreach.record!(lead, operation: 'takeover', channel: 'manual') }]
  }.each do |label, (expected, change)|
    pending = pending_analysis(owner, password, lead, lead.reload.crm_version)
    begin
      change.call
      expected_state = lead.reload.attributes
    ensure
      status, body = finish_analysis(pending)
    end
    check("pending analysis rejects #{label} without persisting a result") do
      status == expected && lead.reload.attributes == expected_state && (status != 404 || !body.include?(lead.content))
    end
    owner_membership = business.memberships.create!(user: owner, role: 'owner') if label == 'membership revocation'
  end

  lead.update!(response_draft: 'Human-controlled draft', approved_draft: 'Human-controlled draft', approved_at: Time.current)
  pending = pending_analysis(owner, password, lead, lead.crm_version)
  begin
    owner_membership.update!(role: 'member')
  ensure
    status = finish_analysis(pending).first
  end
  check('an active member retains owner access and analysis preserves an existing human-controlled draft') do
    status == 303 && lead.reload.response_draft == 'Human-controlled draft' && lead.approved_draft == lead.response_draft
  end

  lead.update!(outreach_state: lead.outreach_state.merge('stopped' => true, 'human_controlled' => false,
    'suppressed_channels' => ['email']))
  check('stopped outreach retains the draft, approval and suppression') do
    state = lead.reload.outreach_state
    analysis_request(owner, password, lead, lead.crm_version).first == 303 &&
      lead.reload.response_draft == 'Human-controlled draft' && lead.approved_draft == lead.response_draft &&
      lead.outreach_state == state
  end

  Thread.current[:reanalysis_failure] = true
  snapshot = lead.attributes
  check('mock provider failure leaves no partial write, activity, or delivery') do
    analysis_request(owner, password, lead, lead.crm_version).first == 503 &&
      lead.reload.attributes == snapshot && ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
  end

  ready = Queue.new
  resume = Queue.new
  discovery = Thread.new do
    Rails.application.executor.wrap do
      Thread.current[:reanalysis_barrier] = [ready, resume]
      LeadIntelligence::Discovery.ingest(user: User.find(owner.id), source: 'Synthetic', business: business.key,
        payload: { url: discovered_source, title: 'Looking for a web developer',
          content: 'I need a web developer to build an ecommerce website for my business. Our company is based in Lagos City.' })
    end
  end
  begin
    raise 'Discovery did not reach mock enrichment' unless ready.pop(timeout: 20)

    discovered = LeadIntelligence::Lead.find_by!(source_url: discovered_source)
    discovered.update!(response_draft: 'Reviewed human discovery draft', approved_draft: 'Reviewed human discovery draft',
      approved_at: Time.current)
    reviewed = discovered.reload.attributes
  ensure
    resume << true
    discovery.join
  end
  check('internal discovery discards stale enrichment after a human reviews the new lead') do
    discovery.value == :created && discovered.reload.attributes == reviewed &&
      ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
  end

  Thread.current[:reanalysis_failure] = false
  check('internal notification bookkeeping permits otherwise current enrichment') do
    status = LeadIntelligence::Discovery.ingest(user: owner, source: 'Synthetic', business: business.key,
      payload: { url: enriched_source, title: 'Need a website',
        content: 'We need to build a website for our new business this week. Our company is based in Lagos City.' })
    enriched = LeadIntelligence::Lead.find_by(source_url: enriched_source)
    status == :created && enriched&.response_draft == 'Synthetic replacement draft' &&
      enriched.alert_status == { 'email' => 'sent' } && ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
  end

  ready = Queue.new
  resume = Queue.new
  revoked = Thread.new do
    Rails.application.executor.wrap do
      Thread.current[:reanalysis_barrier] = [ready, resume]
      LeadIntelligence::Discovery.ingest(user: User.find(owner.id), source: 'Synthetic', business: business.key,
        payload: {url: revoked_source, title: 'Need a website', content: 'I need a web developer for an ecommerce website. Our company is based in Lagos City.'})
    end
  end
  begin
    raise 'Discovery did not reach mock provider' unless ready.pop(timeout: 20)

    discovered = LeadIntelligence::Lead.find_by!(source_url: revoked_source)
    before_revocation = discovered.attributes
    business.memberships.find_by!(user_id: owner.id).destroy!
  ensure
    resume << true
    revoked.join
  end
  check('membership revocation during discovery discards all pending enrichment') do
    revoked.value == :created && discovered.reload.attributes == before_revocation
  end

  business.memberships.create!(user: owner, role: 'owner')
  LeadIntelligence::ProviderAnalysis.singleton_class.prepend(Module.new do
    def call(*arguments, **options)
      if (barrier = Thread.current[:discovery_creation_barrier])
        ready, resume = barrier
        ready << true
        raise 'Discovery creation fixture timed out' unless resume.pop(timeout: 20)
      end
      super
    end
  end)
  ready = Queue.new
  resume = Queue.new
  creating = Thread.new do
    Rails.application.executor.wrap do
      Thread.current[:discovery_creation_barrier] = [ready, resume]
      LeadIntelligence::Discovery.ingest(user: User.find(owner.id), source: 'Synthetic',
        payload: {url: uncommitted_source, title: 'Need a website', content: 'I need an ecommerce website this week. Our company is based in Lagos City.'})
    end
  end
  begin
    raise 'Discovery preparation did not reach the barrier' unless ready.pop(timeout: 20)

    business.memberships.find_by!(user_id: owner.id).destroy!
  ensure
    resume << true
    creating.join
  end
  check('internal default discovery rechecks built-in company membership before initial persistence') do
    creating.value == :irrelevant && !LeadIntelligence::Lead.exists?(source_url: uncommitted_source)
  end
ensure
  if lead
    intents = gateway::Intent.where(lead_id: lead.id)
    gateway::Outbox.where(intent_id: intents.select(:id)).delete_all
    gateway::Audit.where(intent_id: intents.select(:id)).delete_all
    intents.delete_all
    LeadIntelligence::ConversationEntry.where(lead_id: lead.id).delete_all
    lead.destroy!
  end
  LeadIntelligence::Lead.where(source_url: [discovered_source, enriched_source, revoked_source, uncommitted_source], user_id: users.map(&:id)).delete_all
  users.each(&:destroy!)
end
