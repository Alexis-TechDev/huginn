class QualificationReplyJob < ActiveJob::Base
  def perform(id)
    inbound = LeadIntelligence::ConversationEntry.find_by(id:id, kind:'inbound', channel:'email')
    return unless inbound
    lead = inbound.lead
    lead.with_lock do
      state = lead.outreach_state
      return unless LeadIntelligence::ApprovedEmail.enabled?(lead) && state.dig('modes','email') == 'automated' &&
        state['email_invitation'] && !state['stopped'] && !state['human_controlled'] && !state['handoff']
      return unless lead.conversation_entries.maximum(:id) == inbound.id
      # Ambiguous, negative and unrelated responses remain for human review.
      return unless inbound.body.match?(/\A(?:yes[, ]+)?(?:i am|we are|i'm|we're) still interested[.!]?\z/i)
      hours = ENV.fetch('LEAD_OUTREACH_INTERVAL_HOURS','48').to_i.clamp(1,720)
      return if lead.conversation_entries.where(kind:'outbound', channel:'email').where('created_at > ?',hours.hours.ago).exists?
      question = if state['requirements'].blank?
                   lead.business == 'properties' ? 'What would you like to use the property for?' : 'Which project requirement matters most to you?'
                 elsif state['preferred_contact_method'].blank?
                   'How would you prefer to continue this conversation?'
                 end
      return if question.blank? || lead.conversation_entries.exists?(kind:'outbound',body:question)
      entry = lead.conversation_entries.create!(channel:'email',kind:'outbound',reference:"auto-#{inbound.id}",body:question)
      ApprovedEmailJob.perform_later(entry.id)
    end
  end
end
