ActiveRecord::Base.transaction do
  user = User.find_by!(username: 'admin')
  agent = Agents::LeadFollowUpAgent.new(user: user, name: 'Rollback reminder')
  agent.options=agent.default_options
  agent.save!
  lead = user.lead_intelligence_leads.first!
  lead.update!(next_follow_up_at: 5.minutes.ago, status: 'follow_up')
  ENV.update('LEAD_ALERT_EMAIL'=>'review@example.test','EMAIL_FROM_ADDRESS'=>'app@example.test')
  ENV.delete('LEAD_TELEGRAM_BOT_TOKEN')
  LeadIntelligenceMailer.delivery_method = :test
  2.times { agent.check }
  deliveries = ActionMailer::Base.deliveries
  raise unless deliveries.size == 1 && deliveries.first.to == [user.email]
  raise unless LeadIntelligence::Reminder.where(lead:lead,state:'sent').count == 1
  lead.update!(next_follow_up_at: 1.hour.from_now)
  agent.check
  raise unless deliveries.size == 1
  lead.update!(next_follow_up_at: 2.minutes.ago)
  agent.check
  raise unless deliveries.size == 2
  lead.update!(next_follow_up_at: 1.minute.ago,status:'converted')
  agent.check
  raise unless deliveries.size == 2 && agent.memory['last_sweep'].present?
  lead.update!(status:'follow_up')
  LeadIntelligenceMailer.define_singleton_method(:follow_up) { |*| raise Errno::ECONNREFUSED }
  agent.check
  audit=LeadIntelligence::Reminder.find_by!(lead:lead,due_at:lead.next_follow_up_at)
  raise unless audit.state=='retry_pending'
  audit.update_column(:updated_at,6.minutes.ago)
  2.times { agent.check }
  raise unless audit.reload.state=='failed'
  LeadIntelligenceMailer.define_singleton_method(:follow_up) { |*| raise Net::ReadTimeout }
  lead.update!(next_follow_up_at: 10.minutes.ago)
  2.times { agent.check }
  raise unless LeadIntelligence::Reminder.where(lead:lead,state:'unconfirmed').count==1
  puts 'PASS single bounded pre-connection retry and ambiguous response suppression'
  puts 'PASS due, replay, future, rescheduled, converted, internal reviewer routing and heartbeat'
  raise ActiveRecord::Rollback
end
