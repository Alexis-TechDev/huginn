abort 'isolated checks only' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
G = LeadIntelligence::CommunicationGateway
H = LeadIntelligence::IntegrationHub
M = LeadIntelligence::MailboxIngestion
ENV.delete('LEAD_TELEGRAM_BOT_TOKEN')
ENV.delete('EMAIL_FROM_ADDRESS')
def check(label)
  raise "FAIL #{label}" unless yield
  puts "PASS #{label}"
end
%w[devforge properties].each do |business|
  name = "flow_#{SecureRandom.hex(6)}"
  actor = User.create!(username:name,email:"#{name}@example.test",password:SecureRandom.hex(24),admin:true,invitation_code:User::INVITATION_CODES.first)
  LeadIntelligence::Business.for_key(business).memberships.create!(user:actor,role:'owner')
  provider = Agents::OpenaiLlmAgent.new(user:actor,options:{'base_url'=>'http://host.docker.internal:11434/v1','model'=>'qwen2.5:1.5b','lead_structured_ollama'=>true})
  inference = 0
  provider.define_singleton_method(:chat_completion) do |messages:,response_schema:|
    inference += 1
    data = response_schema[:properties].transform_values { |rule| rule[:enum].first }
    {'choices'=>[{'message'=>{'content'=>data.to_json}}]}
  end
  text = business == 'devforge' ? 'I need a professional website developer for my business in Port Harcourt.' : 'I need to buy a residential plot of land in Port Harcourt.'
  payload = {url:"https://example.test/#{name}",content:text,title:text,published_at:Time.current.iso8601}
  args = {user:actor,business:business,source:'Synthetic Phase 3F source',payload:payload,providers:[provider],filters:LeadIntelligence::IntentFilters.new}
  check("#{business}: discovery, rule qualification and simulated Ollama") { LeadIntelligence::Discovery.ingest(**args) == :created && inference == 1 }
  lead = actor.lead_intelligence_leads.sole
  check("#{business}: correct persisted pipeline and replay") { lead.business == business && %w[warm hot].include?(lead.priority) && LeadIntelligence::Discovery.ingest(**args) == :duplicate && inference == 1 }
  credential = actor.user_credentials.create!(credential_name:'synthetic-signing',credential_value:SecureRandom.hex(32))
  uuid = H.register!(actor:actor,business:business,credential_id:credential.id)
  hub = H.new(actor:actor,business:business,public_id:uuid)
  hub.enable!(true)
  hub.map_lead!('person',lead.id)
  connection = H::ConnectionRecord.find_by!(public_id:uuid)
  mailbox = M.new(actor:actor,business:business,connection_id:connection.id)
  box = mailbox.register!(account_id:'fixture-account',address:'inbox@example.test')
  mailbox.bind!(mailbox_id:box,provider_thread_id:'thread',sellbird_thread_id:'sb-thread',person_id:'person',sender:'customer@example.test')
  body = 'Please email me at customer@example.test'
  raw = {id:'event',type:'reply.received',api_version:'2026-11-22',data:{person:{id:'person',email:'customer@example.test'},conversation_id:'sb-thread',text:body}}.to_json
  ts = Time.now.to_i
  mac = OpenSSL::HMAC.hexdigest('SHA256',credential.credential_value,"#{ts}.#{raw}")
  2.times { H.receive!(public_id:uuid,raw:raw,headers:{'Sellbird-Event'=>'reply.received','Sellbird-Delivery'=>'event','Sellbird-Signature'=>"t=#{ts},v1=#{mac}"}) }
  event = H::Inbox.find_by!(connection_record_id:connection.id,external_id:'event')
  envelope = {'id'=>'message','account_id'=>'fixture-account','thread_id'=>'thread','internet_message_id'=>'<synthetic@example.test>',
    'from'=>'customer@example.test','to'=>['inbox@example.test'],'cc'=>[],'text'=>body,'forwarded'=>false,'attachments'=>[],
    'sent_at'=>Time.current.iso8601,'received_at'=>Time.current.iso8601,'subject'=>'Synthetic reply','references'=>[],'in_reply_to'=>''}
  reader = M::FixtureReader.new(account_id:'fixture-account',messages:[envelope])
  2.times { raise unless mailbox.ingest!(mailbox_id:box,event_id:event.id,reader:reader) == 'ingested' }
  inbound = lead.conversation_entries.where(kind:'inbound').sole
  check("#{business}: independent mailbox evidence, thread history and dedup") { inbound.body == body && lead.reload.outreach_state['human_controlled'] }
  ai = LeadIntelligence::AiManagement.new(actor:actor,business:business)
  ai.configure!
  ai.profile!(name:name,enabled:true,tasks:['draft_review'])
  response = {'choices'=>[{'message'=>{'content'=>{summary:"Synthetic draft for #{business}",confidence:'high'}.to_json}}]}
  result = ai.generate!(key:name,task:'draft_review',text:body,transport:LeadIntelligence::AiProviders::MockTransport.new([response]))
  lead.update!(response_draft:result[:output]['summary'])
  LeadIntelligence::Outreach.record!(lead,operation:'email',channel:'email',body:'customer@example.test',reference:inbound.id)
  LeadIntelligence::Outreach.record!(lead,operation:'permit_email',channel:'email',reference:inbound.id)
  # Explicit harness calls are not production bridges or autonomous decisions.
  G.configure!(actor:actor,business:business,enabled:true,stopped:false)
  G.global_stop!(actor:actor,stopped:false)
  proposal = ->(key) do
    item = G.propose!(actor:actor,business:business,lead_id:lead.id,key:key,recipient:'customer@example.test',subject:'Synthetic review',content:lead.response_draft)
    G.approve!(actor:actor,business:business,id:item.id,digest:item.digest,revision:item.revision)
    G::Outbox.find_by!(intent_id:item.id)
  end
  transport = G::MockDelivery.new
  pending = proposal.call('takeover')
  check("#{business}: mailbox takeover blocks delivery") { G.dispatch!(id:pending.id,actor:actor,transport:transport) == 'canceled' && transport.calls.empty? }
  LeadIntelligence::Outreach.record!(lead,operation:'return',channel:'email')
  LeadIntelligence::Outreach.record!(lead,operation:'draft_only',channel:'email')
  pending = proposal.call('draft-only')
  check("#{business}: legacy draft-only channel also blocks gateway") { G.dispatch!(id:pending.id,actor:actor,transport:transport) == 'canceled' && transport.calls.empty? }
  LeadIntelligence::Outreach.record!(lead,operation:'approval_required',channel:'email')
  pending = proposal.call('reviewed')
  2.times { G.dispatch!(id:pending.id,actor:actor,transport:transport) }
  check("#{business}: explicit human approval, one mock receipt and audit") { pending.reload.status == 'succeeded' && transport.calls.size == 1 && G::Audit.exists?(intent_id:pending.intent_id,actor_id:actor.id,action:'dispatched') }
  timeout = proposal.call('uncertain')
  G.dispatch!(id:timeout.id,actor:actor,transport:G::MockDelivery.new(timeout:true))
  G.reconcile!(actor:actor,business:business,id:timeout.id,outcome:'canceled',receipt:'mock-'+'f'*24)
  check("#{business}: reviewed mock uncertainty reconciliation") { timeout.reload.status == 'canceled' && G::Audit.exists?(intent_id:timeout.intent_id,action:'reconciled') }
  # Remove only this fixture's rows, respecting all foreign keys.
  intents=G::Intent.where(creator_id:actor.id)
  G::Audit.where(intent_id:intents.select(:id)).or(G::Audit.where(actor_id:actor.id)).delete_all
  G::Outbox.where(intent_id:intents.select(:id)).delete_all
  intents.delete_all
  G::Policy.where(business:business).delete_all
  policy=LeadIntelligence::AiManagement::Policy.find_by!(business:business)
  [LeadIntelligence::AiManagement::Audit,LeadIntelligence::AiManagement::Request,LeadIntelligence::AiManagement::Profile].each { |klass| klass.where(policy_id:policy.id).delete_all }
  policy.destroy!
  M::Match.where(event_id:event.id).delete_all
  M::Message.where(mailbox_id:box).delete_all
  M::ThreadRecord.where(mailbox_id:box).delete_all
  M::Mailbox.where(id:box).delete_all
  [H::Audit,H::Inbox,H::Mapping,H::Capability].each { |klass| klass.where(connection_record_id:connection.id).delete_all }
  connection.destroy!
  lead.conversation_entries.klass.where(lead_id:lead.id).delete_all
  lead.destroy!
  actor.user_credentials.delete_all
  actor.lead_intelligence_memberships.delete_all
  actor.destroy!
end
G::Stop.find_by!(name:'global').update!(stopped:true)
raise unless ActiveJob::Base.queue_adapter.enqueued_jobs.empty?
puts 'PASS both-business synthetic service composition; no live or autonomous bridge asserted'
