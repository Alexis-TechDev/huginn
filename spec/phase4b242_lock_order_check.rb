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
    password: SecureRandom.hex(24), admin: true, invitation_code: User::INVITATION_CODES.first, confirmed_at: Time.current)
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

  # R0-C: Verify dispatch! claim locks Intent before Outbox (no AB-BA deadlock with revise!)
  stop.reload.update!(stopped: false)
  r0c_box = outbox_for.call('r0c-lock-order')
  r0c_intent = gateway::Intent.find(r0c_box.intent_id)
  r0c_mock = gateway::MockDelivery.new
  dispatch_pid = Queue.new
  dispatch_start = Queue.new
  dispatch_worker = on_connection(pool) do |connection|
    dispatch_pid << connection.select_value('SELECT pg_backend_pid()').to_i
    await(dispatch_start)
    gateway.dispatch!(id: r0c_box.id, actor: actor, transport: r0c_mock)
  end
  dpid = await(dispatch_pid)
  r0c_result = nil
  begin
    lead.with_lock do
      r0c_intent.with_lock do
        dispatch_start << true
        pool.with_connection do |connection|
          holder = connection.select_value('SELECT pg_backend_pid()').to_i
          raise 'R0-C fixture reused the dispatch connection' if holder == dpid

          ActiveRecord::Base.uncached do
            Timeout.timeout(4) do
              loop do
                if connection.select_value("SELECT #{holder} = ANY(pg_blocking_pids(#{dpid}))")
                  connection.execute('SELECT pg_stat_clear_snapshot()')
                  waiting_sql = connection.select_value("SELECT query FROM pg_stat_activity WHERE pid = #{dpid}")
                  raise "Dispatch waited on unexpected table: #{waiting_sql}" unless waiting_sql&.include?('"communication_intents"')

                  break
                end
                sleep 0.01
              end
            end
          end
        end
        gateway.cancel_scope!(gateway::Intent.where(id: r0c_intent.id), actor: actor, reason: 'r0c_revision_lock_check')
      end
    end
    r0c_result = finish(dispatch_worker)
  ensure
    dispatch_start << true
    finish(dispatch_worker) rescue nil
  end
  raise "Unexpected R0-C lock-order outcome: #{r0c_result}" unless r0c_result == 'canceled' &&
    r0c_box.reload.status == 'canceled' && r0c_mock.calls.empty?
  puts 'PASS R0-C dispatch! claim blocks on Intent before Outbox without deadlock'

  # R0-C: Concurrent revise! vs dispatch! race across two live PostgreSQL connections
  8.times do |idx|
    race_box = outbox_for.call("r0c-race-#{idx}")
    race_intent_id = race_box.intent_id
    race_mock = gateway::MockDelivery.new
    go_revise = Queue.new
    go_dispatch = Queue.new
    t_revise = on_connection(pool) do
      await(go_revise)
      begin
        gateway.revise!(actor: actor, business: business.key, id: race_intent_id,
          recipient: recipient, subject: "Revised #{idx}", content: "Revised body #{idx}")
        :revised
      rescue gateway::Denied
        :denied
      end
    end
    t_dispatch = on_connection(pool) do
      await(go_dispatch)
      gateway.dispatch!(id: race_box.id, actor: actor, transport: race_mock)
    end
    go_revise << true
    go_dispatch << true
    rev_out = finish(t_revise)
    disp_out = finish(t_dispatch)
    r_intent = gateway::Intent.find(race_intent_id)
    r_box = gateway::Outbox.find(race_box.id)
    valid = if rev_out == :revised
              disp_out == 'canceled' && r_intent.revision == 2 && r_intent.status == 'draft' &&
                r_box.status == 'canceled' && race_mock.calls.empty?
            else
              rev_out == :denied && disp_out == 'succeeded' && r_intent.status == 'succeeded' &&
                r_box.status == 'succeeded' && race_mock.calls.size == 1
            end
    raise "Invalid R0-C concurrent race state (#{idx}): rev=#{rev_out} disp=#{disp_out} intent=#{r_intent.status}/r#{r_intent.revision} box=#{r_box.status} calls=#{race_mock.calls.size}" unless valid
  end
  puts 'PASS R0-C concurrent revise! vs dispatch! completes with zero deadlocks and valid serialized state across 8 races'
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
