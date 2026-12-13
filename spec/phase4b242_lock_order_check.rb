require 'timeout'

db = ActiveRecord::Base.connection_db_config
abort 'Disposable PostgreSQL required' unless db.database == 'dfs1b_checks' && db.adapter == 'postgresql'
gateway = LeadIntelligence::CommunicationGateway
telegram = LeadIntelligence::CompanyTelegram
pool = ActiveRecord::Base.connection_pool
stop = gateway::Stop.find_by!(name: 'global')
abort 'Run with the disposable emergency stop enabled' unless stop.stopped?

def await(queue)
  queue.pop(timeout: 10) || raise('Timed out waiting for the lock-order fixture')
end

def finish(thread)
  raise 'Concurrent operation did not finish' unless thread.join(12)

  thread.value
end

def on_connection(pool, &work)
  Thread.new do
    pool.with_connection do |connection|
      connection.execute("SET lock_timeout = '5s'")
      begin
        work.call(connection)
      ensure
        connection.execute('RESET lock_timeout')
      end
    end
  end
end

begin
  actor = User.create!(username: "locktest_#{SecureRandom.hex(5)}", email: "#{SecureRandom.hex(6)}@example.test",
    password: SecureRandom.hex(24), admin: true, invitation_code: User::INVITATION_CODES.first)
  business = LeadIntelligence::Business.create!(key: "client_#{SecureRandom.hex(8)}", name: 'Lock order fixture',
    category: 'Synthetic', search_keywords: 'fixture')
  business.memberships.create!(user: actor, role: 'owner')
  gateway.configure!(actor: actor, business: business.key, enabled: true, stopped: false)
  gateway.global_stop!(actor: actor, stopped: false)
  lead = actor.lead_intelligence_leads.create!(business: business.key, priority: 'hot', source: 'Synthetic',
    source_url: 'https://example.test/lock-order', fingerprint: SecureRandom.hex(24), content: 'Synthetic request')
  recipient = 'lock-order@example.test'
  evidence = lead.conversation_entries.create!(kind: 'inbound', channel: 'email', reference: 'fixture',
    body: "Please email me at #{recipient}")
  lead.update!(outreach_state: {'email' => recipient, 'email_invitation' => evidence.id})
  integration = telegram::Integration.new(business_id: business.id, enabled: true, verified_at: Time.current,
    preferences: ['lead_alert', 'follow_up'])
  integration.sealed_token = telegram.seal_token(integration, 'fixture-credential')
  integration.save!
  destination = integration.destinations.create!(chat_id: 42_042, kind: 'private', verified_at: Time.current)
  transport_calls = Queue.new
  request = lambda do |_credential, operation, **_fields|
    raise 'Telegram transport entered a transaction' if pool.with_connection(&:transaction_open?)

    transport_calls << operation
  end
  send_alert = lambda do |event, **options|
    snapshot = telegram.snapshot(business, event, reviewer_id: actor.id)
    telegram.deliver(lead: lead, event: event, snapshot: snapshot, request: request, **options)
  end
  outbox_for = lambda do |key|
    intent = gateway.propose!(actor: actor, business: business.key, lead_id: lead.id, key: key,
      recipient: recipient, subject: 'Fixture', content: 'Synthetic review')
    gateway.approve!(actor: actor, business: business.key, id: intent.id, digest: intent.digest, revision: intent.revision)
    gateway::Outbox.find_by!(intent_id: intent.id)
  end

  box = outbox_for.call('overlap')
  mock = gateway::MockDelivery.new
  worker_pid = Queue.new
  worker_start = Queue.new
  worker = on_connection(pool) do |connection|
    worker_pid << connection.select_value('SELECT pg_backend_pid()').to_i
    await(worker_start)
    send_alert.call('lead_alert')
  end
  pid = await(worker_pid)
  original_allowed = gateway.method(:allowed?)
  gateway.define_singleton_method(:allowed?) do |*args|
    worker_start << true
    pool.with_connection do |connection|
      holder = connection.select_value('SELECT pg_backend_pid()').to_i
      raise 'Fixture reused the gateway connection' if holder == pid

      ActiveRecord::Base.uncached do
        Timeout.timeout(4) do
          loop do
            if connection.select_value("SELECT #{holder} = ANY(pg_blocking_pids(#{pid}))")
              connection.execute('SELECT pg_stat_clear_snapshot()')
              waiting_sql = connection.select_value("SELECT query FROM pg_stat_activity WHERE pid = #{pid}")
              raise 'Telegram waited on a row other than the global stop' unless waiting_sql&.include?('"communication_stops"')

              break
            end
            sleep 0.01
          end
        end
      end
    end
    original_allowed.call(*args)
  end
  begin
    raise 'Gateway did not complete' unless gateway.dispatch!(id: box.id, actor: actor, transport: mock) == 'succeeded'
    raise 'Authorized Telegram send did not complete' unless finish(worker)
  ensure
    gateway.define_singleton_method(:allowed?, original_allowed)
    worker_start << true
    finish(worker)
  end
  raise 'Duplicate delivery' unless mock.calls.size == 1 && transport_calls.size == 1 &&
    gateway.dispatch!(id: box.id, actor: actor, transport: mock) == 'succeeded' &&
    !send_alert.call('lead_alert') && mock.calls.size == 1 && transport_calls.size == 1
  puts 'PASS two PostgreSQL sessions contend on Stop before Lead, then each channel delivers exactly once'

  lead.update!(next_follow_up_at: 1.minute.ago)
  due = lead.reload.next_follow_up_at
  stopped_box = outbox_for.call('stop-during-dispatch')
  claimed = Queue.new
  resume = Queue.new
  after_claim = proc do |row|
    if row.id == stopped_box.id && row.saved_change_to_status? && row.status == 'claimed'
      claimed << true
      await(resume)
    end
  end
  gateway::Outbox.after_update_commit(after_claim)
  blocked_mock = gateway::MockDelivery.new
  dispatch = on_connection(pool) { gateway.dispatch!(id: stopped_box.id, actor: actor, transport: blocked_mock) }
  begin
    await(claimed)
    gateway.global_stop!(actor: actor, stopped: true)
    raise 'Telegram reached transport after stop' if send_alert.call('follow_up', due_at: due)
  ensure
    resume << true
    result = finish(dispatch)
    gateway::Outbox.skip_callback(:commit, :after, after_claim)
  end
  claim_key = "#{lead.id}:follow_up:#{due.utc.iso8601(6)}:#{destination.id}"
  raise 'An operation passed a committed emergency stop' unless result == 'canceled' && blocked_mock.calls.empty? &&
    transport_calls.size == 1 && !telegram::DispatchClaim.exists?(delivery_key: claim_key)
  puts 'PASS a stop committed during an in-flight gateway dispatch denies both channels without transport or a Telegram claim'
ensure
  stop.reload.update!(stopped: true)
  if actor
    intents = gateway::Intent.where(creator_id: actor.id)
    gateway::Audit.where(intent_id: intents.select(:id)).or(gateway::Audit.where(actor_id: actor.id)).delete_all
    gateway::Outbox.where(intent_id: intents.select(:id)).delete_all
    intents.delete_all
  end
  if integration&.persisted?
    telegram::Audit.where(integration_id: integration.id).delete_all
    integration.destroy!
  end
  if lead
    telegram::DispatchClaim.where('delivery_key LIKE ?', "#{lead.id}:%").delete_all
    LeadIntelligence::ConversationEntry.where(lead_id: lead.id).delete_all
    lead.destroy!
  end
  if business
    gateway::Policy.where(business: business.key).delete_all
    business.destroy!
  end
  actor&.destroy!
end
