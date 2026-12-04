abort 'isolated DB required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
G = LeadIntelligence::CommunicationGateway
def check(label)
  raise "FAIL #{label}" unless yield
  puts "PASS #{label}"
end
def denied
  yield
  false
rescue ArgumentError, LeadIntelligence::IntegrationHub::Denied, ActiveRecord::RecordNotFound
  true
end
if ENV['COMM_RECOVER'] == 'true'
  actor = User.find_by!(username:'comm_phase3e_fixture')
  intent = G::Intent.find_by!(creator_id:actor.id,operation_key:'restart-claim')
  box = G::Outbox.find_by!(intent_id:intent.id)
  mock = G::MockDelivery.new
  check('restart never resends a committed claim') { G.dispatch!(id:box.id,actor:actor,transport:mock) == 'claimed' && mock.calls.empty? }
  G.reconcile!(actor:actor,business:'devforge',id:box.id,outcome:'canceled',receipt:'mock-' + '0'*24)
  check('controlled mock reconciliation does not requeue') { box.reload.status == 'canceled' && mock.calls.empty? }
  ids = G::Intent.where(creator_id:actor.id).pluck(:id)
  G::Audit.where(intent_id:ids).or(G::Audit.where(actor_id:actor.id)).delete_all
  G::Outbox.where(intent_id:ids).delete_all
  G::Intent.where(id:ids).delete_all
  leads = LeadIntelligence::Lead.where(user_id:actor.id)
  LeadIntelligence::ConversationEntry.where(lead_id:leads.select(:id)).delete_all
  leads.delete_all
  LeadIntelligence::Membership.where(user_id:actor.id).delete_all
  actor.destroy!
  G::Policy.where(business:'devforge').delete_all
  G::Stop.find_by!(name:'global').update!(stopped:true)
  puts 'PASS only synthetic communication fixtures removed'
  exit
end
abort 'Previous fixture requires recovery/cleanup' if User.exists?(username:'comm_phase3e_fixture')
abort 'Communication test requires unconfigured isolated policies' if G::Policy.exists?
fixture_password = SecureRandom.hex(24)
actor = User.create!(username:'comm_phase3e_fixture',email:'comm-phase3e@example.test',password:fixture_password,admin:true,invitation_code:User::INVITATION_CODES.first)
LeadIntelligence::Business.for_key('devforge').memberships.create!(user:actor,role:'owner')
G.configure!(actor:actor,business:'devforge',enabled:true,stopped:false)
G.global_stop!(actor:actor,stopped:false)
lead = LeadIntelligence::Lead.create!(user:actor,business:'devforge',source:'fixture',source_url:'https://example.test/phase3e',
  content:'Synthetic request only',fingerprint:SecureRandom.hex(32),response_draft:'Synthetic reviewed reply')
evidence = lead.conversation_entries.create!(kind:'inbound',channel:'email',reference:'invitation',body:'Please email me at fixture@example.test')
lead.update!(outreach_state:{'email'=>'fixture@example.test','email_invitation'=>evidence.id})
fields = {recipient:'fixture@example.test',subject:'Fixture subject',content:'Synthetic reviewed reply',attachments:[]}
make = ->(key, overrides = {}) { G.propose!(actor:actor,business:'devforge',lead_id:lead.id,key:key,**fields.merge(overrides)) }
approve = ->(intent) { G.approve!(actor:actor,business:'devforge',id:intent.id,digest:intent.digest,revision:intent.revision); G::Outbox.find_by!(intent_id:intent.id,revision:intent.revision) }
rollback_intent = make.call('rollback')
original_audit = G.method(:audit)
G.define_singleton_method(:audit) do |action, **args|
  raise 'synthetic audit storage failure' if action == 'approved'
  original_audit.call(action,**args)
end
begin
  approve.call(rollback_intent)
rescue RuntimeError => error
  raise unless error.message == 'synthetic audit storage failure'
ensure
  G.define_singleton_method(:audit,original_audit)
end
check('approval and outbox roll back together on audit failure') { rollback_intent.reload.status == 'draft' && !G::Outbox.exists?(intent_id:rollback_intent.id) }
intent = make.call('one')
check('duplicate proposal returns one immutable operation identity') { make.call('one').id == intent.id && denied { make.call('one',content:'Altered') } }
check('cross-business proposals and autonomous policies denied') do
  denied { G.propose!(actor:actor,business:'properties',lead_id:lead.id,key:'other',**fields) } &&
    denied { G.configure!(actor:actor,business:'devforge',autonomy:'bounded_autonomous',enabled:true) }
end
check('AI supplied authorization field rejected') { denied { G.propose!(actor:actor,business:'devforge',lead_id:lead.id,key:'ai',**fields,approved:true) } }
box = approve.call(intent)
check('external adapter and default dispatch disabled') { G.dispatch!(id:box.id,actor:actor) == 'disabled' && box.reload.status == 'pending' }
old = intent.digest
G.revise!(actor:actor,business:'devforge',id:intent.id,**fields.merge(attachments:[{'name'=>'fixture.txt','reference'=>'fixture-only','sha256'=>'a'*64}]))
check('attachment revision invalidates approval and pending outbox') { intent.reload.approval_digest.nil? && box.reload.status == 'canceled' && denied { G.approve!(actor:actor,business:'devforge',id:intent.id,digest:old,revision:1) } }
box = approve.call(intent)
mock = G::MockDelivery.new
threads = 3.times.map do
  Thread.new { ActiveRecord::Base.connection_pool.with_connection { G.dispatch!(id:box.id,actor:User.find(actor.id),transport:mock) } }
end
threads.each(&:value)
check('concurrent delivery creates exactly one mock receipt') { mock.calls.size == 1 && box.reload.status == 'succeeded' && box.receipt.start_with?('mock-') }
G.dispatch!(id:box.id,actor:actor,transport:mock)
check('completed replay cannot send twice') { mock.calls.size == 1 }
original_state = lead.outreach_state.deep_dup
{
  'suppressed'=>original_state.merge('suppressed_channels'=>['email']),
  'taken-over'=>original_state.merge('human_controlled'=>true),
  'revoked'=>original_state.except('email_invitation')
}.each do |reason,state|
  pending = approve.call(make.call("recheck-#{reason}"))
  lead.update_column(:outreach_state,state) # fixture: deliberately bypass callbacks to test final gate
  check("final dispatch independently rejects #{reason}") { G.dispatch!(id:pending.id,actor:actor,transport:mock) == 'canceled' && mock.calls.size == 1 }
  lead.update_column(:outreach_state,original_state)
end
pending = approve.call(make.call('owner-change'))
other_owner = User.where.not(id:actor.id).first!
lead.update_column(:user_id,other_owner.id)
check('final dispatch rejects changed CRM ownership') { G.dispatch!(id:pending.id,actor:actor,transport:mock) == 'canceled' && mock.calls.size == 1 }
lead.update_column(:user_id,actor.id)
box = approve.call(make.call('channel'))
G::Policy.find_by!(business:'devforge').update!(channels:[])
check('dispatch rechecks revoked channel permission') { G.dispatch!(id:box.id,actor:actor,transport:mock) == 'canceled' && mock.calls.size == 1 }
G::Policy.find_by!(business:'devforge').update!(channels:['email'])
box = approve.call(make.call('membership'))
membership = LeadIntelligence::Membership.find_by!(user_id:actor.id)
membership.update!(role:'member')
check('revoked reviewer cannot dispatch') { denied { G.dispatch!(id:box.id,actor:actor,transport:mock) } && mock.calls.size == 1 }
membership.update!(role:'owner')
G.cancel!(actor:actor,business:'devforge',id:box.intent_id)
box = approve.call(make.call('timeout'))
timeout = G::MockDelivery.new(timeout:true)
2.times { G.dispatch!(id:box.id,actor:actor,transport:timeout) }
check('timeout stays uncertain without retries') { box.reload.status == 'uncertain' && timeout.calls.size == 1 }
box = approve.call(make.call('takeover'))
LeadIntelligence::Outreach.record!(lead,operation:'takeover',channel:'manual')
check('takeover cancels queued communication') { box.reload.status == 'canceled' && G.dispatch!(id:box.id,actor:actor,transport:mock) == 'canceled' }
LeadIntelligence::Outreach.record!(lead,operation:'return',channel:'manual')
box = approve.call(make.call('revoke'))
lead.update!(outreach_state:lead.outreach_state.except('email_invitation'))
check('consent removal cancels pending intent') { box.reload.status == 'canceled' }
lead.update!(outreach_state:lead.outreach_state.merge('email_invitation'=>evidence.id))
box = approve.call(make.call('stop'))
G.global_stop!(actor:actor,stopped:true)
check('global emergency stop cancels pending intent') { box.reload.status == 'canceled' }
G.global_stop!(actor:actor,stopped:false)
box = approve.call(make.call('business-stop'))
G.configure!(actor:actor,business:'devforge',enabled:true,stopped:true)
check('business emergency stop cancels pending intent') { box.reload.status == 'canceled' }
G.configure!(actor:actor,business:'devforge',enabled:true,stopped:false)
box = approve.call(make.call('suppression'))
LeadIntelligence::Outreach.record!(lead,operation:'inbound',channel:'email',body:'Unsubscribe',reference:'optout')
check('opt-out cancels pending communications') { box.reload.status == 'canceled' }
check('legacy automatic and direct mailer paths cannot bypass') do
  denied { LeadIntelligence::Outreach.record!(lead,operation:'automated',channel:'email') } &&
    denied { LeadIntelligenceMailer.approved_reply(lead,'Unreviewed','fixture@example.test').message } &&
    denied { LeadIntelligence::ApprovedEmail.deliver!(lead,'unbound') }
end
check('generic Huginn mailer rejects prospect recipients and permits owner notifications') do
  denied { SystemMailer.send_message(internal_actor_id:actor.id,to:'prospect@example.test',subject:'fixture',groups:[]).message } &&
    SystemMailer.send_message(internal_actor_id:actor.id,to:actor.email,subject:'fixture',groups:[]).message.to == [actor.email]
end
# Fresh fixture lead state only, never changing existing customer consent.
lead.update!(outreach_state:{'email'=>'fixture@example.test','email_invitation'=>evidence.id})
box = approve.call(make.call('wrong-recipient',recipient:'other@example.test'))
check('dispatch rechecks recipient against independently recorded invitation') { G.dispatch!(id:box.id,actor:actor,transport:mock) == 'canceled' && mock.calls.size == 1 }
# Exercise current UI approval bridge, never legacy body-only authorization.
lead.update!(approved_draft:lead.response_draft)
review = LeadIntelligence::ApprovedEmail.prepare!(lead,actor:actor,reviewed_digest:LeadIntelligence::ApprovedEmail.snapshot_digest(lead))
ENV['LEAD_OUTREACH_EMAIL_ENABLED_DEVFORGE']='true'
ENV['EMAIL_FROM_ADDRESS']='fixture@example.test'
2.times { LeadIntelligence::ApprovedEmail.deliver!(lead,Digest::SHA256.hexdigest(lead.response_draft),actor:actor) }
entry = lead.conversation_entries.find_by!(reference:"gateway-#{review.id}")
ApprovedEmailJob.perform_now(entry.id)
check('legacy UI bridge creates one gateway entry and cannot deliver externally') { lead.conversation_entries.where(reference:entry.reference).count == 1 && G::Outbox.find_by!(intent_id:review.id).status == 'pending' }
G.cancel!(actor:actor,business:'devforge',id:review.id)
review = LeadIntelligence::ApprovedEmail.prepare!(lead,actor:actor,reviewed_digest:LeadIntelligence::ApprovedEmail.snapshot_digest(lead))
check('explicit reapproval after cancellation creates a new revision') { review.revision == 2 && G::Outbox.where(intent_id:review.id).count == 2 }
# HTTP rendering and stale-envelope approval protection through the existing controller.
session = ActionDispatch::Integration::Session.new(Rails.application)
session.host! 'localhost:3000'
session.get('/users/sign_in')
token = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')&.[]('content')
session.post('/users/sign_in',params:{authenticity_token:token,user:{login:actor.username,password:fixture_password}})
path = Rails.application.routes.url_helpers.lead_intelligence_path(lead,business:'devforge')
session.get(path)
check('existing detail route renders exact email review identity') { session.response.status == 200 && session.response.body.include?('fixture@example.test') }
token = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')&.[]('content')
previous_approval_time = lead.reload.approved_at
session.patch(path,params:{authenticity_token:token,lead:{version:lead.crm_version,approve:'1',draft_digest:Digest::SHA256.hexdigest(lead.response_draft),envelope_digest:'stale'}})
check('controller rejects stale envelope without replacing approval') { session.response.redirect? && G::Intent.find(review.id).revision == 2 && lead.reload.approved_at == previous_approval_time && session.request.flash[:alert].to_s.include?('Review the recipient') }
session.patch(path,params:{authenticity_token:token,lead:{version:lead.crm_version,approve:'1',draft_digest:Digest::SHA256.hexdigest(lead.response_draft),envelope_digest:LeadIntelligence::ApprovedEmail.snapshot_digest(lead)}})
check('controller accepts an exact reviewer-approved envelope') { session.response.redirect? && lead.reload.approved_at.present? && G::Intent.find(review.id).status == 'queued' }
# Crash after durable claim, before receipt: a subsequent process must not retry.
box = approve.call(make.call('restart-claim'))
crash = G::MockDelivery.new
crash.define_singleton_method(:deliver) { |*args, **kwargs| raise Interrupt, 'synthetic process interruption' }
begin
  G.dispatch!(id:box.id,actor:actor,transport:crash)
rescue Interrupt
end
check('interruption preserves claim outside delivery transaction') { box.reload.status == 'claimed' && box.attempts == 1 }
check('no live mail or autonomous reply queued') { ActionMailer::Base.deliveries.empty? && ActiveJob::Base.queue_adapter.enqueued_jobs.none? { |j| j[:job] == QualificationReplyJob } }
puts 'Run COMM_RECOVER=true in a second Rails process to finish recovery and cleanup.'
