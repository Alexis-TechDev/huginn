module LeadIntelligence
  class ApprovedEmail
    def self.enabled?(lead)
      ENV["LEAD_OUTREACH_EMAIL_ENABLED_#{lead.business.upcase}"] == 'true' && ENV['EMAIL_FROM_ADDRESS'].present?
    end

    def self.reply_address(lead)
      address = ENV["LEAD_INBOUND_ADDRESS_#{lead.business.upcase}"].presence
      return unless address && address.match?(URI::MailTo::EMAIL_REGEXP) && ENV["LEAD_INBOUND_EMAIL_SECRET_#{lead.business.upcase}"].present?
      mailbox, domain = address.split('@', 2)
      signature = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, [lead.business,lead.id,lead.outreach_state['email']].join(':')).first(24)
      "#{mailbox}+dfs#{lead.id}-#{signature}@#{domain}"
    end

    def self.suppressed?(lead)
      address = lead.outreach_state['email'].to_s.downcase
      Lead.where(business:lead.business).where("outreach_state @> ? AND lower(outreach_state->>'email') = ?", {stopped:true}.to_json, address).exists?
    end

    def self.deliver!(lead, digest)
      lead.with_lock do
        state = lead.outreach_state
        raise ArgumentError, 'Email outreach is unavailable' unless enabled?(lead) && !suppressed?(lead) && !state['stopped'] &&
          state.dig('modes','email') != 'draft_only' && state['email_invitation'] && state['email'].present?
        draft = lead.approved_draft
        raise ArgumentError, 'Review the current draft before sending' unless draft.present? &&
          draft == lead.response_draft && Digest::SHA256.hexdigest(draft) == digest
        reference = "approved-#{digest}"
        return if lead.conversation_entries.exists?(channel:'email', reference:reference)
        entry = lead.conversation_entries.create!(kind:'outbound', channel:'email', reference:reference, body:draft)
        ApprovedEmailJob.perform_later(entry.id)
      end
    end
  end
end
