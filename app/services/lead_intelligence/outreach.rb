module LeadIntelligence
  class Outreach
    STOP = /\b(?:stop|unsubscribe|opt[ -]?out|leave me alone|remove me|(?:do not|don['’]t|never) (?:call|contact|message|email|text)|no more (?:calls|messages|emails))\b/i

    def self.record!(lead, operation:, channel:, body: nil, reference: nil)
      lead.with_lock do
        state = lead.outreach_state.deep_dup
        attrs = {}
        case operation
        when 'inbound'
          existing = lead.conversation_entries.find_by(channel: channel, reference: reference)
          return existing if existing && existing.kind == 'inbound' && existing.body == body
          raise ArgumentError, 'Message reference already used' if existing
          if body.to_s.match?(/\b(?:no calls|no phone calls|withdraw (?:my )?(?:call )?consent)\b/i)
            state.delete('handoff')
            state.delete('consent_entry_id')
          end
          if body.to_s.match?(STOP)
            state['stopped'] = true
            state['suppressed_channels'] = (Array(state['suppressed_channels']) | [channel])
            state.delete('consent_entry_id')
            state.delete('handoff')
          end
        when 'revoke'
          state.delete('handoff')
          state.delete('consent_entry_id')
          body = 'Call permission revoked'
        when 'takeover', 'return', 'stop'
          state['human_controlled'] = operation != 'return'
          state.delete('handoff') if operation == 'return'
          if operation == 'stop'
            state['stopped'] = true
            state.delete('handoff')
            state.delete('consent_entry_id')
          end
          body = operation.humanize
        when 'edit', 'reject'
          attrs = {response_draft: operation == 'edit' ? body : nil, approved_draft: nil, approved_at: nil}
          body = lead.response_draft.presence || 'Draft rejected' if operation == 'reject'
        when 'permit_email'
          evidence = lead.conversation_entries.where(kind: 'inbound').find_by(id: reference)
          address = state['email'].to_s
          raise ArgumentError, 'Record an invitation to email the supplied address' unless evidence && address.present? &&
            evidence.body.match?(/\A(?:please )?email me at #{Regexp.escape(address)}[.!]?\z/i)
          state['email_invitation'] = evidence.id
          body = 'Verified invitation to reply by email'
        when 'automated'
          raise ArgumentError, 'Approved email automation requires an invited address and a delivered first message' unless
            channel == 'email' && ApprovedEmail.enabled?(lead) && state['email_invitation'] && !state['stopped'] &&
            !state['human_controlled'] && lead.conversation_entries.where(channel:'email', kind:'delivery',body:'Accepted by email transport').exists?
          state['modes'] = (state['modes'] || {}).merge(channel => 'automated')
          body = 'Reviewer authorized qualification replies on this email conversation'
        when 'draft_only', 'approval_required'
          state['modes'] = (state['modes'] || {}).merge(channel => operation)
          body = operation.humanize
        when 'recommend'
          raise ArgumentError, 'Outreach stopped' if state['stopped']
          question = if state['requirements'].blank?
                       lead.business == 'properties' ? 'Which area and type of property are you considering?' : 'Which features would you like us to build?'
                     elsif state['phone'].blank?
                       'If you would like a representative to follow up, how would you prefer to stay in touch?'
                     elsif state['consent_entry_id'].blank?
                       'May a representative call the number you shared to discuss your requirements?'
                     else
                       'Thank you for confirming. Is there a convenient time for a call?'
                     end
          body = question
          attrs = {response_draft: body, approved_draft: nil, approved_at: nil}
        when 'requirements', 'phone', 'email', 'consent', 'timeline', 'preferred_contact_method', 'budget'
          evidence = lead.conversation_entries.where(kind: 'inbound', channel: channel).find_by(id: reference)
          raise ArgumentError, 'Select evidence from this conversation' unless evidence && body.present? && evidence.body.include?(body)
          raise ArgumentError, 'Outreach stopped' if state['stopped']
          case operation
          when 'phone'
            raise ArgumentError, 'Enter the supplied phone number' unless body.match?(/\A\+?[\d ()-]+\z/) && (7..15).cover?(body.count('0-9'))
            state.delete('consent_entry_id') unless state['phone'] == body
          when 'email'
            raise ArgumentError, 'Enter the supplied email' unless body.match?(URI::MailTo::EMAIL_REGEXP)
          when 'consent'
            raise ArgumentError, 'Record the supplied phone first' unless state['phone'].present?
            raise ArgumentError, 'Review the full explicit permission to call' unless body == evidence.body && body.match?(/\A(?:yes[,!.]?\s*)?(?:(?:you|your (?:agent|representative|team)) (?:can|may) call me|please call me|i agree to (?:a|the) call)[.! ]*\z/i)
            state['consent_entry_id'] = evidence.id
            state['consent_channel'] = channel
            state['consent_timestamp'] = evidence.created_at.iso8601
          end
          if operation == 'email' && state['email'] != body
            state.delete('email_invitation')
            state['modes'] = (state['modes'] || {}).merge('email' => 'approval_required')
          end
          state[operation + '_source'] = evidence.id
          state[operation] = body
          state.delete('handoff')
          reference = nil
        when 'assign'
          membership = lead.business_record.memberships.joins(:user).find_by(user_id: reference, role: %w[owner admin])
          raise ArgumentError, 'Select an active business reviewer' unless membership && membership.user.active_for_authentication?
          state['reviewer_id'] = membership.user_id
          body = "Assigned to #{membership.user.username}"
        when 'handoff'
          raise ArgumentError, 'Review requirements, supplied phone and explicit call consent first' unless !state['stopped'] && state.values_at('requirements','phone','consent_entry_id').all?(&:present?)
          return if state['handoff']
          state['handoff'] = true
          state['human_controlled'] = true
          body = "Qualified for human contact · #{lead.assigned_reviewer.username}"
        else
          raise ArgumentError, 'Unknown conversation action'
        end
        entry = lead.conversation_entries.create!(kind: operation, channel: channel, body: body,
          reference: operation == 'inbound' ? reference : SecureRandom.uuid)
        lead.update!(attrs.merge(outreach_state: state))
        if operation == 'inbound' && channel == 'email' && state.dig('modes','email') == 'automated' && !state['stopped'] && !state['human_controlled']
          QualificationReplyJob.perform_later(entry.id)
        end
        HandoffNotificationJob.perform_later(entry.id) if operation == 'handoff'
        entry
      end
    end
  end
end
