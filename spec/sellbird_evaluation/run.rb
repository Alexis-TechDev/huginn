# bundle exec rails runner spec/sellbird_evaluation/run.rb in the isolated check container
require_relative 'adapter'
abort 'Isolated database required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
LeadIntelligenceMailer.delivery_method = :test
ENV['LEAD_OUTREACH_EMAIL_ENABLED_DEVFORGE'] = 'true'
ENV['EMAIL_FROM_ADDRESS'] = 'reviewer@example.test'

def verify(label)
  raise "Failed: #{label}" unless yield
  puts "PASS #{label}"
end

def rejected
  yield
  false
rescue SellbirdEvaluation::Rejected
  true
end

class SimulatedTransportTimeout
  def initialize(_settings); end

  def deliver!(_mail)
    self.class.attempts += 1
    raise Net::ReadTimeout
  end

  class_attribute :attempts, default: 0
end

def signed(vector, id, changes = {})
  event = JSON.parse(vector.fetch('raw')).merge('id' => id).merge(changes)
  raw = JSON.generate(event)
  stamp = vector.fetch('now')
  mac = OpenSSL::HMAC.hexdigest('SHA256', 'phase2-public-vector', "#{stamp}.#{raw}")
  [raw, {'Sellbird-Delivery' => id, 'Sellbird-Event' => event['type'], 'Sellbird-Signature' => "t=#{stamp},v1=#{mac}"}]
end

ActiveRecord::Base.transaction do
  ActiveRecord::Base.connection.execute(<<~SQL)
    CREATE TEMP TABLE phase2_receipts (
      id bigserial PRIMARY KEY, workspace text NOT NULL, kind text NOT NULL,
      external_id text NOT NULL, lead_id bigint NOT NULL, content_hash text NOT NULL,
      UNIQUE(workspace, kind, external_id)
    ) ON COMMIT DROP
  SQL
  name = "sb_#{SecureRandom.hex(5)}"
  user = User.create!(username: name, password: SecureRandom.hex(22), email: "#{name}@example.test",
    invitation_code: User::INVITATION_CODES.first)
  leads = %w[devforge properties].map do |business|
    record = LeadIntelligence::Business.for_key(business)
    record.memberships.find_or_create_by!(user: user) { |m| m.role = 'owner' }
    LeadIntelligence::Lead.create!(user: user, business: business, source: 'synthetic',
      source_url: 'https://fixture.invalid/request', content: 'Synthetic evaluation', fingerprint: SecureRandom.uuid)
  end
  lead, other = leads
  vector = JSON.parse(File.read(File.join(__dir__, 'reply_wire.json')))
  event = JSON.parse(vector['raw'])
  data = event.fetch('data')
  msg = {person: 'p1', thread: 't1', campaign: 'c1', mailbox: 'fixture-inbox', message_id: 'm1', body: data['text']}
  mailbox = {event['id'] => msg}
  links = {'p1' => lead.id, 'foreign' => other.id}
  adapter = SellbirdEvaluation::Adapter.new(business: 'devforge', owner: user, workspace: 'fixture-dfs',
    secret: 'phase2-public-vector', links: links, mailbox: mailbox)
  receive = ->(raw, headers) { adapter.receive(raw, headers, now: vector['now']) }
  wire = vector.values_at('raw', 'headers')
  verify('upstream signed reply recorded in the Rails email conversation') do
    receive.call(*wire) == :applied && lead.conversation_entries.where(kind: 'inbound').sole.body == msg[:body]
  end
  verify('same event replay ignored') { receive.call(*wire) == :duplicate }
  mailbox['evt_second'] = msg
  receive.call(*signed(vector, 'evt_second'))
  verify('different event ID for the same mailbox message produces one entry') { lead.conversation_entries.where(kind: 'inbound').count == 1 }
  verify('changed content under an accepted event ID rejected') do
    rejected { receive.call(*signed(vector, event['id'], 'data' => data.merge('text' => 'altered'))) }
  end
  verify('tampered body, unsigned request, stale signature and forged delivery header rejected') do
    rejected { receive.call(wire[0] + ' ', wire[1]) } && rejected { receive.call(wire[0], {}) } &&
      rejected { adapter.receive(*wire, now: vector['now'] + 301) } &&
      rejected { receive.call(wire[0], wire[1].merge('Sellbird-Delivery' => 'evt_wrong')) }
  end
  verify('foreign business mapping and wrong workspace key denied') do
    wrong_key = SellbirdEvaluation::Adapter.new(business: 'properties', owner: user, workspace: 'fixture-properties',
      secret: SecureRandom.hex(32), links: {'p1' => other.id}, mailbox: mailbox)
    rejected { adapter.projection('foreign') } && rejected { wrong_key.receive(*wire, now: vector['now']) } &&
      other.conversation_entries.empty?
  end
  verify('external send and approval instructions rejected') do
    %w[message.send draft.approved].all? { |type| rejected { receive.call(*signed(vector, 'evt_command', 'type' => type)) } }
  end
  delayed = signed(vector, 'evt_delayed')
  verify('missing mailbox evidence rolls back receipt so retry can succeed') do
    denied = rejected { receive.call(*delayed) }
    mailbox['evt_delayed'] = msg.merge(message_id: 'm2')
    denied && receive.call(*delayed) == :applied && lead.conversation_entries.where(kind: 'inbound').count == 2
  end
  row = {'id' => 't1', 'campaign_id' => 'c1', 'prospect_id' => 'p1',
    'draft' => {'id' => 'd1', 'body' => 'Synthetic draft for human review.', 'approved' => true}}
  import = ->(r, prior) { adapter.import_draft(r, campaign: 'c1', thread: 't1', prior_revision: prior) }
  baseline = adapter.projection('p1')[:draft_revision]
  verify('campaign and thread bound draft proposal stays unapproved and replays once') do
    rejected { import.call(row.merge('campaign_id' => 'foreign'), baseline) } &&
      import.call(row, baseline) == :applied && import.call(row, baseline) == :duplicate &&
      lead.reload.approved_draft.nil? && lead.response_draft == row['draft']['body'] &&
      !adapter.projection('p1')[:reviewed]
  end
  changed = row.merge('draft' => {'id' => 'd2', 'body' => 'Revised synthetic draft.'})
  verify('stale model revision cannot overwrite reviewer edits') { rejected { import.call(changed, baseline) } }
  record = ->(operation, body = nil, reference = nil) do
    LeadIntelligence::Outreach.record!(lead, operation: operation, channel: 'email', body: body, reference: reference)
  end
  digest = adapter.projection('p1')[:draft_revision]
  invite = record.call('inbound', 'Please email me at fixture@example.test', 'fixture-invitation')
  record.call('email', 'fixture@example.test', invite.id)
  record.call('permit_email', nil, invite.id)
  verify('Rails refuses delivery of an unapproved Sellbird draft') do
    begin
      LeadIntelligence::ApprovedEmail.deliver!(lead, digest)
      false
    rescue ArgumentError
      true
    end
  end
  # Simulate a local reviewer decision. No adapter method can write this approval.
  lead.update!(approved_at: Time.current, approved_draft: lead.response_draft)
  verify('review decision projects from Rails without accepting remote approval') { adapter.projection('p1')[:reviewed] }
  prior_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.size
  LeadIntelligence::ApprovedEmail.deliver!(lead, digest)
  entry = lead.conversation_entries.where(kind: 'outbound').sole
  takeover = data.merge('needs_you' => true, 'text' => 'Please involve a person.')
  mailbox['evt_escalate'] = msg.merge(message_id: 'm3', body: takeover['text'])
  receive.call(*signed(vector, 'evt_escalate', 'data' => takeover))
  before = ActionMailer::Base.deliveries.size
  ApprovedEmailJob.perform_now(entry.id)
  verify('escalation cancels pending delivery and blocks a new draft') do
    lead.reload.outreach_state['human_controlled'] && rejected { import.call(changed, digest) } &&
      lead.conversation_entries.find_by!(reference: "dispatch-#{entry.id}").body.include?('Canceled') &&
      ActionMailer::Base.deliveries.size == before
  end
  record.call('return')
  import.call(changed, digest)
  verify('edited draft invalidates previous approval') { !adapter.projection('p1')[:reviewed] }
  lead.reload.update!(approved_at: Time.current, approved_draft: lead.response_draft)
  LeadIntelligence::ApprovedEmail.deliver!(lead, adapter.projection('p1')[:draft_revision])
  failed = lead.conversation_entries.where(kind: 'outbound').last
  begin
    LeadIntelligenceMailer.delivery_method = SimulatedTransportTimeout
    2.times { ApprovedEmailJob.perform_now(failed.id) }
  ensure
    LeadIntelligenceMailer.delivery_method = :test
  end
  verify('uncertain mock delivery is recorded and replay makes no second attempt') do
    SimulatedTransportTimeout.attempts == 1 &&
      lead.conversation_entries.find_by!(reference: "dispatch-#{failed.id}").body.include?('Unconfirmed')
  end
  third = row.merge('draft' => {'id' => 'd3', 'body' => 'Final synthetic proposal.'})
  import.call(third, adapter.projection('p1')[:draft_revision])
  lead.reload.update!(approved_at: Time.current, approved_draft: lead.response_draft)
  LeadIntelligence::ApprovedEmail.deliver!(lead, adapter.projection('p1')[:draft_revision])
  queued = lead.conversation_entries.where(kind: 'outbound').last
  lead.update!(outreach_state: lead.outreach_state.merge('modes' => {'email' => 'automated'}))
  mailbox['evt_auto'] = msg.merge(message_id: 'm5')
  verify('existing automatic conversation is quarantined without enqueuing a reply') do
    rejected { receive.call(*signed(vector, 'evt_auto')) } &&
      !SellbirdEvaluation::Receipt.exists?(external_id: 'evt_auto')
  end
  stop = data.merge('text' => 'Unsubscribe')
  mailbox['evt_stop'] = msg.merge(message_id: 'm4', body: stop['text'])
  receive.call(*signed(vector, 'evt_stop', 'data' => stop))
  ApprovedEmailJob.perform_now(queued.id)
  verify('withdrawal suppresses the address and cancels a previously approved email') do
    lead.reload.outreach_state['stopped'] && LeadIntelligence::ApprovedEmail.suppressed?(lead) &&
      ActionMailer::Base.deliveries.size == before && rejected { import.call(row.merge('draft' => {'id' => 'd3', 'body' => 'Another'}), digest) }
  end
  verify('only the three explicit Rails reviewer simulations queued jobs') do
    ActiveJob::Base.queue_adapter.enqueued_jobs.size == prior_jobs + 3 && prior_jobs.zero?
  end
  raise ActiveRecord::Rollback
end
