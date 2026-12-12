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

    def self.snapshot(lead)
      return if lead.outreach_state['email'].blank? || lead.response_draft.blank?
      CommunicationGateway.envelope(recipient:lead.outreach_state['email'],
        subject:"Your enquiry with #{lead.business_record.name}",content:lead.response_draft)
    rescue CommunicationGateway::Denied
      nil
    end

    def self.snapshot_digest(lead)
      data = snapshot(lead)
      Digest::SHA256.hexdigest(data.to_json) if data
    end

    def self.reviewed?(lead)
      return false unless lead.approved_draft.present? && lead.approved_draft == lead.response_draft
      return true unless snapshot(lead)
      CommunicationGateway::Intent.exists?(business:lead.business,lead_id:lead.id,
        operation_key:"legacy-#{lead.id}-#{snapshot_digest(lead)}",status:%w[queued succeeded])
    end

    def self.prepare!(lead, actor:, reviewed_digest:)
      raise ArgumentError, 'Review the recipient and complete message again' unless reviewed_digest.present? && reviewed_digest == snapshot_digest(lead)
      data = snapshot(lead)
      intent = CommunicationGateway.propose!(actor:actor,business:lead.business,lead_id:lead.id,
        key:"legacy-#{lead.id}-#{reviewed_digest}",**data.symbolize_keys)
      if intent.status == 'canceled'
        intent = CommunicationGateway.revise!(actor:actor,business:lead.business,id:intent.id,**data.symbolize_keys)
      end
      CommunicationGateway.approve!(actor:actor,business:lead.business,id:intent.id,digest:intent.digest,revision:intent.revision)
    end

    def self.deliver!(lead, digest, actor: nil)
      raise ArgumentError, 'An authenticated reviewer is required' unless actor
      CommunicationGateway.authorize!(actor,lead.business)
      lead.with_lock do
        state = lead.outreach_state
        raise ArgumentError, 'Email outreach is unavailable' unless enabled?(lead) && !suppressed?(lead) && !state['stopped'] &&
          state.dig('modes','email') != 'draft_only' && state['email_invitation'] && state['email'].present?
        draft = lead.approved_draft
        raise ArgumentError, 'Review the current draft before sending' unless draft.present? &&
          draft == lead.response_draft && Digest::SHA256.hexdigest(draft) == digest
        intent = CommunicationGateway::Intent.find_by(business:lead.business,lead_id:lead.id,
          operation_key:"legacy-#{lead.id}-#{snapshot_digest(lead)}",status:'queued')
        raise ArgumentError, 'Review the complete message through the communication gateway' unless intent
        reference = "gateway-#{intent.id}"
        return if lead.conversation_entries.exists?(channel:'email', reference:reference)
        entry = lead.conversation_entries.create!(kind:'outbound', channel:'email', reference:reference, body:draft)
        lead.update!(updated_at: lead.next_crm_timestamp)
        ApprovedEmailJob.perform_later(entry.id)
      end
    end
  end
end
