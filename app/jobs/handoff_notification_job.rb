class HandoffNotificationJob < ActiveJob::Base
  def perform(entry_id)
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
    reviewer = lead.assigned_reviewer
    membership = reviewer.lead_intelligence_memberships.find_by(business: lead.business_record)
    names = ["reviewer_telegram_chat_id_#{lead.business}", 'reviewer_telegram_chat_id']
    destinations = reviewer.user_credentials.where(credential_name: names).pluck(:credential_name, :credential_value).to_h
    chat = destinations.values_at(*names).find(&:present?)
    unless chat && membership && lead.business_record.active? && reviewer.active_for_authentication? &&
        !membership.muted_channels.include?('telegram') && ENV['LEAD_TELEGRAM_BOT_TOKEN'].present?
      return attempt.update!(body: 'Telegram unavailable for assigned reviewer')
    end
    state = lead.reload.outreach_state
    return attempt.update!(body: 'Canceled') unless state['handoff'] && state['consent_entry_id'] && !state['stopped']
    details = state.slice('requirements', 'timeline', 'budget', 'preferred_contact_method', 'phone', 'email', 'consent').map do |field, value|
      "#{field.humanize}: #{value.to_s.first(180)}"
    end
    prefix = lead.title.to_s.start_with?('TEST/SIMULATION') ? "TEST/SIMULATION · " : ""
    LeadIntelligence::Alerts.telegram("#{prefix}QUALIFIED FOR HUMAN CONTACT\nProspect: #{lead.author.presence || "CRM ##{lead.id}"}\nCall Consent: YES\nConversation summary: #{state['requirements'].to_s.first(180)}. Contact supplied and permission recorded.\n#{details.join("\n")}\nReview the conversation and call permission in the CRM.\n#{LeadIntelligence::Alerts.message(lead)}", chat_id: chat)
    attempt.update!(body: 'Telegram accepted')
  rescue StandardError => error
    raise unless attempt
    attempt.update!(body: "Delivery unconfirmed (#{error.class})")
  end
end
