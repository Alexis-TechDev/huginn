module RevenueOS
  module Success
    class VoiceCallService
      class AuthorizationError < StandardError; end
      class AutonomyDisabledError < AuthorizationError; end
      class ConsentRequiredError < AuthorizationError; end
      class InvalidStateError < StandardError; end

      def self.record_simulated_call!(
        actor:, account:, business:, direction:, consent_recorded:,
        duration_seconds:, disposition:, transcript_summary:,
        deal: nil, renewal: nil, ip_address: nil
      )
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        raise AuthorizationError, 'Actor is not authorized for this workspace' unless ctx

        brain_ctx = RevenueOS::Brain::ContextAssembler.build(account: ctx.account, business: ctx.business)
        raise AuthorizationError, 'Unable to assemble workspace Business Brain context' unless brain_ctx

        autonomy_level = brain_ctx.dig(:profile, :ai_autonomy_level).to_s.presence || 'A1'
        if autonomy_level == 'A0'
          raise AutonomyDisabledError, 'Voice AI call logging is disabled (A0) for this workspace'
        end

        dir = direction.to_s
        consented = consent_recorded == true
        if dir == 'outbound_authorized' && !consented
          raise ConsentRequiredError, 'Explicit recorded consent is required for outbound_authorized voice calls'
        end

        if deal.present?
          unless deal.is_a?(RevenueOS::Sales::Deal) && deal.customer_account_id == ctx.account.id && deal.business_id == ctx.business.id
            raise InvalidStateError, 'Deal does not belong to this workspace'
          end
        end

        if renewal.present?
          unless renewal.is_a?(RevenueOS::Success::Renewal) && renewal.customer_account_id == ctx.account.id && renewal.business_id == ctx.business.id
            raise InvalidStateError, 'Renewal does not belong to this workspace'
          end
        end

        ActiveRecord::Base.transaction do
          log = RevenueOS::Success::VoiceCallLog.create!(
            customer_account: ctx.account,
            business: ctx.business,
            deal: deal,
            renewal: renewal,
            created_by_user: actor,
            direction: dir,
            consent_recorded: consented,
            autonomy_level_snapshot: autonomy_level,
            duration_seconds: Integer(duration_seconds),
            disposition: disposition.to_s,
            transcript_summary: transcript_summary.to_s.strip,
            brain_context_snapshot: brain_ctx,
            created_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'success.voice_call_logged',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: log,
            metadata: {
              direction: log.direction,
              consent_recorded: log.consent_recorded,
              autonomy_level_snapshot: log.autonomy_level_snapshot,
              disposition: log.disposition,
              duration_seconds: log.duration_seconds,
              grounded_entry_count: Array(brain_ctx[:approved_entries]).size
            },
            ip_address: ip_address
          )

          log
        end
      end
    end
  end
end
