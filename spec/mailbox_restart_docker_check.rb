abort 'isolated DB required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
fixture = JSON.parse(File.read('/tmp/mail-restart-fixture.json'))
hub = LeadIntelligence::IntegrationHub
mail = LeadIntelligence::MailboxIngestion
user = User.find(fixture['user'])
conn = hub::ConnectionRecord.find(fixture['connection'])
ready, start = Queue.new, Queue.new
threads = 3.times.map do
  Thread.new do
    ActiveRecord::Base.connection_pool.with_connection do
      ready << true
      start.pop
      mail.new(actor:User.find(user.id),business:'devforge',connection_id:conn.id).ingest!(
        mailbox_id:fixture['mailbox'],event_id:fixture['event'],
        reader:mail::FixtureReader.new(account_id:'account1',messages:[fixture['envelope']]))
    end
  end
end
3.times { ready.pop }
3.times { start << true }
raise unless threads.map(&:value) == ['ingested']*3
entry = mail::Message.find_by!(mailbox_id:fixture['mailbox'],provider_message_id:'restart-message')
raise unless LeadIntelligence::ConversationEntry.where(id:entry.entry_id,body:'Restart fixture').count == 1
raise unless hub::Audit.where(connection_record_id:conn.id,action:'mail_ingested',external_id:'restart').count == 1
raise unless ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
puts 'PASS restarted process and three overlapping retries produce one history entry and zero jobs'
service = mail.new(actor:user,business:'devforge',connection_id:conn.id)
mail::Message.where(mailbox_id:fixture['mailbox']).update_all(expires_at:1.day.ago)
raise unless service.expire! > 0
raise if mail::Message.where(mailbox_id:fixture['mailbox']).where.not(sealed_evidence:nil).exists?
puts 'PASS retention purge after restart'
ActiveRecord::Base.transaction do
  ids = hub::Inbox.where(connection_record_id:conn.id).select(:id)
  mail::Match.where(event_id:ids).delete_all
  mail::Message.where(mailbox_id:fixture['mailbox']).delete_all
  mail::ThreadRecord.where(mailbox_id:fixture['mailbox']).delete_all
  mail::Mailbox.where(id:fixture['mailbox']).delete_all
  [hub::Audit,hub::Inbox,hub::Mapping,hub::Capability].each { |model| model.where(connection_record_id:conn.id).delete_all }
  conn.destroy!
  LeadIntelligence::ConversationEntry.where(lead_id:LeadIntelligence::Lead.where(user:user).select(:id)).delete_all
  LeadIntelligence::Lead.where(user:user).delete_all
  user.destroy!
end
File.delete('/tmp/mail-restart-fixture.json')
