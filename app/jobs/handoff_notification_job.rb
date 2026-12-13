class HandoffNotificationJob < ActiveJob::Base
  def perform(entry_id, snapshot = nil)
    return unless snapshot

    entry = LeadIntelligence::ConversationEntry.find_by(id: entry_id, kind: 'handoff')
    return unless entry
    lead = entry.lead
    reference = "handoff-#{entry.id}"
    attempt = lead.with_lock do
      return unless lead.outreach_state['handoff'] && !lead.outreach_state['stopped'] &&
        lead.conversation_entries.where(kind: 'handoff').maximum(:id) == entry.id
      return if lead.conversation_entries.exists?(channel: 'manual', reference: reference)
      lead.conversation_entries.create!(channel: 'manual', reference: reference, kind: 'internal_alert', body: 'Telegram delivery claimed')
    end
    delivered = LeadIntelligence::CompanyTelegram.deliver(lead: lead, event: 'handoff', snapshot: snapshot, entry_id: entry.id)
    attempt.update!(body: delivered ? 'Telegram accepted' : 'Telegram authorization denied')
  rescue StandardError => error
    raise unless attempt
    attempt.update!(body: "Delivery unconfirmed (#{error.class})")
  end
end
