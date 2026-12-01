ActiveRecord::Base.transaction do
  lead = LeadIntelligence::Lead.first!
  lead.update!(outreach_state: {})
  def record(lead, action, body = nil, reference = nil)
    LeadIntelligence::Outreach.record!(lead, operation: action, channel: 'manual', body: body, reference: reference)
  end
  def denied
    yield
    raise 'Unexpected successful transition'
  rescue ArgumentError
    true
  end
  source = lead.source_url
  first = record(lead, 'inbound', 'I need a business website.', 'sample-1')
  raise unless first == record(lead, 'inbound', first.body, first.reference)
  record(lead, 'requirements', first.body, first.id)
  phone = record(lead, 'inbound', 'My test number is +1 202 555 0143', 'sample-2')
  record(lead, 'phone', '+1 202 555 0143', phone.id)
  denied { record(lead, 'handoff') }
  denied { record(lead, 'consent', phone.body, phone.id) }
  record(lead, 'takeover')
  raise unless lead.reload.outreach_state['human_controlled']
  record(lead, 'return')
  raise if lead.reload.outreach_state['human_controlled']
  consent = record(lead, 'inbound', 'Yes, you may call me.', 'sample-3')
  record(lead, 'consent', consent.body, consent.id)
  ActiveJob::Base.queue_adapter = :test
  record(lead, 'handoff')
  raise unless lead.reload.outreach_state['handoff'] && lead.source_url == source
  other = LeadIntelligence::Lead.where.not(id: lead.id).first!
  denied { record(other, 'consent', consent.body, consent.id) }
  email = record(lead, 'inbound', 'Please email me at sample@example.test', 'sample-email')
  record(lead, 'email', 'sample@example.test', email.id)
  record(lead, 'permit_email', nil, email.id)
  ENV["LEAD_OUTREACH_EMAIL_ENABLED_#{lead.business.upcase}"] = 'true'
  ENV["LEAD_INBOUND_ADDRESS_#{lead.business.upcase}"] = 'crm@example.test'
  ENV["LEAD_INBOUND_EMAIL_SECRET_#{lead.business.upcase}"] = 'local-test-only'
  ENV['EMAIL_FROM_ADDRESS'] = 'sales@example.test'
  LeadIntelligenceMailer.delivery_method = :test
  draft = 'Fixture reply for simulated delivery'
  lead.update!(response_draft: draft, approved_draft: draft)
  digest = Digest::SHA256.hexdigest(draft)
  before = ActionMailer::Base.deliveries.length
  2.times { LeadIntelligence::ApprovedEmail.deliver!(lead,digest) }
  outbound = lead.conversation_entries.where(kind:'outbound',reference:"approved-#{digest}").sole
  2.times { ApprovedEmailJob.perform_now(outbound.id) }
  raise unless ActionMailer::Base.deliveries.length == before + 1 && ActionMailer::Base.deliveries.last.to == ['sample@example.test']
  lead.user.user_credentials.find_or_initialize_by(credential_name:"reviewer_telegram_chat_id_#{lead.business}").update!(credential_value:'private-fixture')
  ENV['LEAD_TELEGRAM_BOT_TOKEN'] = 'fixture'
  sent = []
  LeadIntelligence::Alerts.define_singleton_method(:telegram) { |message, chat_id:| sent << [message,chat_id] }
  # Reconfirm after editing evidence and explicitly hand off again.
  record(lead,'handoff') unless lead.outreach_state['handoff']
  handoff = lead.conversation_entries.where(kind:'handoff').last
  2.times { HandoffNotificationJob.perform_now(handoff.id) }
  raise unless sent.size == 1 && sent.first.first.include?(source) && sent.first.last == 'private-fixture'
  record(lead,'return')
  LeadIntelligence::Outreach.record!(lead, operation:'automated',channel:'email')
  outbound.update_column(:created_at,4.days.ago)
  incoming = LeadIntelligence::Outreach.record!(lead, operation:'inbound',channel:'email',body:'I am still interested.',reference:'email-3')
  QualificationReplyJob.perform_now(incoming.id)
  auto = lead.conversation_entries.find_by!(reference:"auto-#{incoming.id}")
  record(lead,'takeover')
  ApprovedEmailJob.perform_now(auto.id)
  raise unless ActionMailer::Base.deliveries.length == before + 1
  failing_draft = 'Fixture SMTP failure'
  lead.update!(approved_draft:failing_draft,response_draft:failing_draft)
  LeadIntelligence::ApprovedEmail.deliver!(lead,Digest::SHA256.hexdigest(failing_draft))
  failed = lead.conversation_entries.where(kind:'outbound').last
  LeadIntelligenceMailer.define_singleton_method(:approved_reply) { |*| raise Net::ReadTimeout }
  ApprovedEmailJob.perform_now(failed.id)
  raise unless lead.conversation_entries.find_by!(reference:"dispatch-#{failed.id}").body.include?('Unconfirmed')
  puts 'PASS uncertain SMTP delivery recorded without automatic resend'
  puts 'PASS simulated handoff Telegram once and takeover cancels queued automated email'
  puts 'PASS invited and approved email accepted by simulated transport exactly once'
  record(lead, 'inbound', 'Please stop messaging me.', 'sample-4')
  denied { record(lead, 'recommend') }
  denied { record(lead, 'handoff') }
  record(lead, 'return')
  raise unless lead.reload.outreach_state['stopped'] && !lead.outreach_state['consent_entry_id']
  puts 'PASS deduplication, source traceability, supplied contact, consent evidence, handoff, isolation, takeover, return, opt-out'
  session = ActionDispatch::Integration::Session.new(Rails.application)
  session.host! 'localhost:3000'
  route = "/lead_inbound/#{lead.business}/email"
  payload = {MessageStream:'inbound',MessageID:'webhook-1',OriginalRecipient:LeadIntelligence::ApprovedEmail.reply_address(lead),
             FromFull:{Email:'sample@example.test'},StrippedTextReply:'I am reviewing the project scope.'}
  session.post(route,params:payload,as: :json)
  raise 'Missing webhook authentication' unless session.response.status == 401
  headers = {'Authorization'=>ActionController::HttpAuthentication::Basic.encode_credentials(lead.business,'local-test-only')}
  2.times { session.post(route,params:payload,as: :json,headers:headers); raise "Webhook returned #{session.response.status}" unless session.response.status == 200 }
  raise unless lead.conversation_entries.where(reference:'webhook-1').count == 1
  puts 'PASS simulated authenticated Postmark inbound and duplicate replay'
  raise ActiveRecord::Rollback
end
