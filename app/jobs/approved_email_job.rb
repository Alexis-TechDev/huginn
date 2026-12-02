class ApprovedEmailJob < ActiveJob::Base
  def perform(id)
    entry = LeadIntelligence::ConversationEntry.find_by(id:id,channel:'email',kind:'outbound')
    return unless entry
    gateway = LeadIntelligence::CommunicationGateway
    unless entry.reference.match?(/\Agateway-\d+\z/)
      gateway.audit('policy_denied',business:entry.lead.business,reason:'legacy_unbound_approval')
      return
    end
    intent = gateway::Intent.find_by(id:entry.reference.delete_prefix('gateway-'),lead_id:entry.lead_id)
    return unless intent&.approver_id
    box = gateway::Outbox.find_by(intent_id:intent.id,revision:intent.revision)
    return unless box
    gateway.dispatch!(id:box.id,actor:User.find(intent.approver_id))
  end
end
