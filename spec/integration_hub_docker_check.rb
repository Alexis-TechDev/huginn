# Run "ingest" and "recover" in separate Rails runner processes with the same PHASE3_RUN.
abort 'isolated database required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
run = ENV.fetch('PHASE3_RUN')
abort 'invalid fixture identifier' unless /\A[a-f0-9]{12}\z/.match?(run)
hub = LeadIntelligence::IntegrationHub
business = LeadIntelligence::Business.for_key('devforge')
name = "phase3_#{run}"
phase = ENV.fetch('PHASE3_STEP')
abort 'unexpected step' unless %w[ingest recover].include?(phase)

def check(label)
  raise "Failed #{label}" unless yield
  puts "PASS #{label}"
end

def refuses(error)
  yield
  false
rescue error
  true
end

if phase == 'ingest'
  user = User.create!(username: name, email: "#{name}@example.test", password: SecureRandom.hex(24), invitation_code: User::INVITATION_CODES.first)
  business.memberships.find_or_initialize_by(user: user).update!(role: 'owner')
  cred = user.user_credentials.create!(credential_name: 'phase3_fixture', credential_value: SecureRandom.hex(32))
  public_id = hub.register!(actor: user, business: business.key, credential_id: cred.id)
  service = hub.new(actor: user, business: business.key, public_id: public_id)
  connection = hub::ConnectionRecord.find_by!(public_id: public_id)
  events = hub::Inbox.where(connection_record_id: connection.id)
  audits = hub::Audit.where(connection_record_id: connection.id)
  submit = lambda do |id, person, type = 'reply.received', stamp = Time.now.to_i|
    raw = JSON.generate(id: id, type: type, api_version: '2026-11-22', data: {person: {id: person}})
    mac = OpenSSL::HMAC.hexdigest('SHA256', cred.credential_value, "#{stamp}.#{raw}")
    hub.receive!(public_id: public_id, raw: raw, headers: {'Sellbird-Signature' => "t=#{stamp},v1=#{mac}", 'Sellbird-Event' => type, 'Sellbird-Delivery' => id})
  end
  check('disabled connection denied') { refuses(hub::Denied) { submit.call('e1', 'p1') } }
  service.enable!(true)
  session = ActionDispatch::Integration::Session.new(Rails.application)
  session.host! 'localhost'
  route = "/integration_hooks/#{public_id}"
  body = JSON.generate(id: 'wire1', type: 'reply.received', api_version: '2026-11-22', data: {person: {id: 'wire-person'}})
  stamp = Time.current.to_i
  mac = OpenSSL::HMAC.hexdigest('SHA256', cred.credential_value, "#{stamp}.#{body}")
  headers = {'CONTENT_TYPE' => 'application/json', 'HTTP_SELLBIRD_EVENT' => 'reply.received', 'HTTP_SELLBIRD_DELIVERY' => 'wire1'}
  session.post(route, params: body, headers: headers)
  check('HTTP denies unsigned payload') { session.response.status == 403 }
  session.post(route, params: body, headers: headers.merge('HTTP_SELLBIRD_SIGNATURE' => "t=#{stamp},v1=#{mac}"))
  check('signed HTTP intake stores encrypted recoverable bytes') do
    session.response.status == 202 && service.evidence!('wire1') == body &&
      !events.find_by!(external_id: 'wire1').sealed_payload.include?('wire-person')
  end
  check('expired signature rejected') { refuses(hub::Denied) { submit.call('e1', 'p1', 'reply.received', 6.minutes.ago.to_i) } }
  ready, start = Queue.new, Queue.new
  threads = 3.times.map do
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ready << true
        start.pop
        submit.call('e1', 'p1')
      end
    end
  end
  3.times { ready.pop }
  3.times { start << true }
  check('concurrent duplicate has one receipt and acceptance audit') do
    threads.map(&:value).tally == {accepted: 1, duplicate: 2} && events.where(external_id: 'e1').count == 1 &&
      audits.where(action: 'received', external_id: 'e1').count == 1
  end
  submit.call('e2', 'p2')
  check('altered replay quarantines and preserves original') do
    submit.call('e2', 'p3') == :conflict && events.find_by!(external_id: 'e2').person_id == 'p2' &&
      service.process!('e2') == 'quarantined'
  end
  check('unknown event quarantined') { submit.call('e3', 'p1', 'send') == :quarantined }
  check('missing mapping schedules durable retry') { service.process!('e1') == 'retry' && events.find_by!(external_id: 'e1').retry_at.future? }
  submit.call('unmatched', 'unknown-person')
  time = Time.current
  5.times { |n| service.process!('unmatched', now: time + n.hours) }
  check('exhausted retries quarantine without dropping the receipt') do
    exhausted = events.find_by!(external_id: 'unmatched')
    exhausted.status == 'quarantined' && exhausted.reason == 'missing_mapping' && exhausted.attempts == 5 && exhausted.retry_at.nil?
  end
  lead = LeadIntelligence::Lead.create!(user: user, business: 'properties', source: 'fixture', source_url: 'https://fixture.invalid', content: 'Synthetic', fingerprint: run)
  check('cross-business mapping rejected by service and database') do
    refuses(ActiveRecord::RecordNotFound) { service.map_lead!('p1', lead.id) } &&
      refuses(ActiveRecord::InvalidForeignKey) { hub::Mapping.create!(connection_record_id: connection.id, business: 'devforge', lead_id: lead.id, external_id: 'p1') }
  end
  membership = business.memberships.find_by!(user: user)
  membership.update!(role: 'member')
  check('role revocation applies to existing service') { refuses(hub::Denied) { service.enable!(false) } }
  membership.update!(role: 'owner')
  check('connection cannot be selected through another business') do
    refuses(ActiveRecord::RecordNotFound) { hub.new(actor: user, business: 'properties', public_id: public_id).enable!(true) }
  end
else
  user = User.find_by!(username: name)
  cred = user.user_credentials.find_by!(credential_name: 'phase3_fixture')
  conn = hub::ConnectionRecord.find_by!(user_credential_id: cred.id)
  service = hub.new(actor: user, business: business.key, public_id: conn.public_id)
  events = hub::Inbox.where(connection_record_id: conn.id)
  event = events.find_by!(external_id: 'e1')
  check('new process decrypts original signed evidence') { JSON.parse(service.evidence!('wire1'))['id'] == 'wire1' }
  check('new process recovers receipt and retry budget') { event.status == 'retry' && event.attempts == 1 && service.process!('e1') == 'retry' }
  lead = LeadIntelligence::Lead.create!(user: user, business: business.key, source: 'fixture', source_url: 'https://fixture.invalid', content: 'Synthetic', fingerprint: "lead-#{run}")
  service.map_lead!('p1', lead.id)
  service.reconcile!('e1')
  failure = Class.new(StandardError)
  broken = service.dup
  broken.define_singleton_method(:audit) { |*| raise failure }
  check('failed audit rolls back processing and health') do
    refuses(failure) { broken.process!('e1') } && event.reload.status == 'pending' && event.attempts == 1 &&
      hub::Capability.find_by!(connection_record_id: conn.id).health == 'degraded'
  end
  check('reconciled observation completes exactly once') do
    2.times { service.process!('e1') }
    event.reload.processed_at.present? && event.status == 'processed' && event.attempts == 2 &&
      hub::Audit.where(connection_record_id: conn.id, action: 'processed').count == 1
  end
  ActiveRecord::Base.transaction do
    [hub::Audit, hub::Inbox, hub::Mapping, hub::Capability].each { |model| model.where(connection_record_id: conn.id).delete_all }
    conn.destroy!
    LeadIntelligence::Lead.where(user: user).delete_all
    user.destroy!
  end
end
