class ApprovedEmailJob < ActiveJob::Base
  def perform(id)
    entry = LeadIntelligence::ConversationEntry.find_by(id:id, channel:'email', kind:'outbound')
    return unless entry
    lead = entry.lead
    automatic = entry.reference.start_with?('auto-')
    allowed_draft = ->(state) do
      if automatic
        state.dig('modes','email') == 'automated' && !state['human_controlled'] && !state['handoff']
      else
        lead.approved_draft == entry.body && lead.response_draft == entry.body
      end
    end
    claim = "dispatch-#{entry.id}"
    lead.with_lock do
      return if lead.conversation_entries.exists?(channel:'email', reference:claim)
      state = lead.outreach_state
      authorized = LeadIntelligence::ApprovedEmail.enabled?(lead) && !state['stopped'] &&
        state.dig('modes','email') != 'draft_only' && state['email_invitation'] &&
        allowed_draft.call(state) &&
        lead.user.active_for_authentication? && lead.user.lead_intelligence_businesses.where(active:true,key:lead.business).exists?
      log = lead.conversation_entries.create!(kind:'delivery',channel:'email',reference:claim,body:authorized ? 'Claimed' : 'Canceled')
      return unless authorized
    end
    lead.with_lock do
      log = lead.conversation_entries.find_by!(channel:'email', reference:claim)
      state = lead.outreach_state
      if LeadIntelligence::ApprovedEmail.suppressed?(lead) || state['stopped'] || state.dig('modes','email') == 'draft_only' || !state['email_invitation'] ||
          !allowed_draft.call(state) ||
          lead.conversation_entries.where("id > ?",entry.id).where(kind:%w[takeover stop return email permit_email reject edit revoke inbound]).exists?
        return log.update!(body:'Canceled before delivery')
      end
      begin
        LeadIntelligenceMailer.approved_reply(lead, entry.body, state.fetch('email')).deliver_now
      rescue StandardError => error
        return log.update!(body:"Unconfirmed (#{error.class})")
      end
      log.update!(body:'Accepted by email transport')
    end
  end
end
