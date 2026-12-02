abort 'isolated DB required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
ActiveRecord::Base.transaction do
  hub = LeadIntelligence::IntegrationHub
  service_class = LeadIntelligence::MailboxIngestion
  name = "mail_#{SecureRandom.hex(5)}"
  user = User.create!(username: name, email: "#{name}@example.test", password: SecureRandom.hex(24), invitation_code: User::INVITATION_CODES.first)
  LeadIntelligence::Business.for_key('devforge').memberships.find_or_initialize_by(user: user).update!(role: 'owner')
  credential = user.user_credentials.create!(credential_name: 'mail_fixture', credential_value: SecureRandom.hex(32))
  uuid = hub.register!(actor: user, business: 'devforge', credential_id: credential.id)
  admin = hub.new(actor: user, business: 'devforge', public_id: uuid)
  admin.enable!(true)
  conn = hub::ConnectionRecord.find_by!(public_id: uuid)
  lead = LeadIntelligence::Lead.create!(user: user, business: 'devforge', source: 'fixture', source_url: 'https://fixture.invalid', content: 'Synthetic', fingerprint: name)
  admin.map_lead!('person1', lead.id)
  mailbox = service_class.new(actor: user, business: 'devforge', connection_id: conn.id)
  box = mailbox.register!(account_id: 'account1', address: 'inbox@example.test')
  mailbox.bind!(mailbox_id: box, provider_thread_id: 'thread1', sellbird_thread_id: 'sb1', person_id: 'person1', sender: 'customer@example.test')
  body = 'Synthetic request. ' + 'x' * 4100
  envelope = {'id'=>'message1','account_id'=>'account1','thread_id'=>'thread1','internet_message_id'=>'<message1@example.test>',
    'from'=>'customer@example.test','to'=>['inbox@example.test'],'text'=>body,'forwarded'=>false,'attachments'=>[],
    'sent_at'=>Time.current.iso8601,'received_at'=>Time.current.iso8601,'subject'=>'Synthetic',
    'references'=>[],'in_reply_to'=>'','cc'=>[]}
  event = lambda do |id, text|
    raw = {id: id, type: 'reply.received', api_version: '2026-11-22', data: {person: {id:'person1',email:'customer@example.test'},conversation_id:'sb1',text:text}}.to_json
    ts=Time.now.to_i
    signature=OpenSSL::HMAC.hexdigest('SHA256',credential.credential_value,"#{ts}.#{raw}")
    hub.receive!(public_id:uuid,raw:raw,headers:{'Sellbird-Event'=>'reply.received','Sellbird-Delivery'=>id,'Sellbird-Signature'=>"t=#{ts},v1=#{signature}"})
    hub::Inbox.find_by!(connection_record_id:conn.id,external_id:id).id
  end
  ingest = lambda do |id, messages|
    mailbox.ingest!(mailbox_id:box,event_id:id,reader:service_class::FixtureReader.new(account_id:'account1',messages:messages))
  end
  id=event.call('e1',body.first(4000))
  raise unless ingest.call(id,[]) == 'quarantined'
  raise unless ingest.call(id,[envelope]) == 'ingested'
  2.times { raise unless ingest.call(id,[envelope]) == 'ingested' }
  raise unless lead.conversation_entries.where(kind:'inbound').sole.body == body
  puts 'PASS missing message reconciliation, truncated webhook and exact replay'
  id2=event.call('e2',body.first(4000))
  raise unless ingest.call(id2,[envelope,envelope.merge('id'=>'message2')]) == 'quarantined'
  puts 'PASS ambiguous message identities quarantined'
  id3=event.call('e3','Forwarded fixture')
  raise unless ingest.call(id3,[envelope.merge('id'=>'forward','text'=>'Forwarded fixture','forwarded'=>true)]) == 'quarantined'
  id4=event.call('e4','Other sender')
  raise unless ingest.call(id4,[envelope.merge('id'=>'other','text'=>'Other sender','from'=>'other@example.test')]) == 'quarantined'
  puts 'PASS forwarded and mismatched sender messages quarantined'
  begin
    service_class.new(actor:user,business:'properties',connection_id:conn.id).expire!
    raise 'Unexpected cross-business access'
  rescue ActiveRecord::RecordNotFound
  end
  raise unless ActiveJob::Base.queue_adapter.enqueued_jobs.empty? && lead.reload.outreach_state['human_controlled']
  puts 'PASS business denial and zero outbound jobs'
  id5=event.call('e5','Thread fixture')
  raise unless ingest.call(id5,[envelope.merge('id'=>'wrong-thread','thread_id'=>'thread2','text'=>'Thread fixture')]) == 'quarantined'
  puts 'PASS mismatched provider thread quarantined'
  event.call('e1','Altered event')
  raise unless ingest.call(id,[envelope]) == 'quarantined'
  puts 'PASS altered webhook cannot reuse an ingested match'
  begin
    ActiveRecord::Base.transaction(requires_new: true) do
      service_class::Message.where(mailbox_id:box).update_all(provider_message_id:'changed')
    end
    raise 'Mutable provider identity'
  rescue ActiveRecord::StatementInvalid
  end
  puts 'PASS database rejects provider identity mutation'
  changed=event.call('changed-message',body.first(4000))
  altered=envelope.merge('text'=>body + ' altered')
  raise unless ingest.call(changed,[altered]) == 'quarantined'
  raise unless service_class::Message.find_by!(mailbox_id:box,provider_message_id:'message1').status == 'quarantined'
  puts 'PASS immutable provider ID with changed evidence quarantined'
  stop=event.call('stop-message','Please stop emailing me.')
  raise unless ingest.call(stop,[envelope.merge('id'=>'stop','text'=>'Please stop emailing me.')]) == 'ingested'
  raise unless lead.reload.outreach_state['stopped'] && ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
  puts 'PASS explicit withdrawal preserved without outbound work'
  if ENV['MAIL_RESTART'] == 'seed'
    pending=event.call('restart','Restart fixture')
    raise unless ingest.call(pending,[]) == 'quarantined'
    File.write('/tmp/mail-restart-fixture.json', {user:user.id,connection:conn.id,mailbox:box,event:pending,
      envelope:envelope.merge('id'=>'restart-message','text'=>'Restart fixture')}.to_json)
    next
  end
  service_class::Message.where(mailbox_id:box).update_all(expires_at:1.day.ago)
  raise unless mailbox.expire! > 0 && service_class::Message.where(mailbox_id:box).where.not(sealed_evidence:nil).empty?
  puts 'PASS encrypted evidence retention purge'
  raise ActiveRecord::Rollback
end
