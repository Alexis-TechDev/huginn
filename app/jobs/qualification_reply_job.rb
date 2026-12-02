class QualificationReplyJob < ActiveJob::Base
  def perform(id)
    entry = LeadIntelligence::ConversationEntry.find_by(id:id,kind:'inbound',channel:'email')
    return unless entry
    LeadIntelligence::CommunicationGateway.audit('policy_denied',business:entry.lead.business,reason:'autonomous_delivery_disabled')
  end
end
