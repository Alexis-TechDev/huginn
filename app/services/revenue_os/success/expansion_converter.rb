module RevenueOS
  module Success
    class ExpansionConverter
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.convert_to_opportunity!(actor:, account:, business:, signal:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to convert expansion signals'
        end

        unless signal.is_a?(RevenueOS::Success::ExpansionSignal) && signal.persisted?
          raise ArgumentError, 'signal must be a persisted ExpansionSignal'
        end

        ActiveRecord::Base.transaction do
          locked_signal = RevenueOS::Success::ExpansionSignal.lock('FOR UPDATE').find(signal.id)
          unless locked_signal.customer_account_id == ctx.account.id && locked_signal.business_id == ctx.business.id
            raise InvalidStateError, 'Expansion signal does not belong to this workspace'
          end

          unless locked_signal.status == 'open'
            raise InvalidStateError, "Only open expansion signals can be converted (current status: #{locked_signal.status})"
          end

          scored = RevenueOS::Discovery::LeadScorer.score(
            account: ctx.account,
            business: ctx.business,
            signal_text: locked_signal.signal_text,
            location_text: locked_signal.location_text,
            prospect_name: locked_signal.prospect_name,
            prospect_company: locked_signal.prospect_company
          )

          source_channel = locked_signal.signal_type == 'referral' ? 'referral' : 'manual'

          opportunity = RevenueOS::Discovery::Opportunity.create!(
            customer_account: ctx.account,
            business: ctx.business,
            created_by_user: actor,
            source_channel: source_channel,
            title: locked_signal.title,
            prospect_name: locked_signal.prospect_name,
            prospect_company: locked_signal.prospect_company,
            location_text: locked_signal.location_text,
            signal_text: locked_signal.signal_text,
            score_total: scored[:score_total],
            score_breakdown: scored[:score_breakdown],
            status: 'new'
          )

          locked_signal.update!(
            opportunity: opportunity,
            status: 'converted'
          )

          RevenueOS::AuditEvent.record!(
            action: 'success.expansion_converted',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: locked_signal,
            metadata: {
              signal_type: locked_signal.signal_type,
              opportunity_id: opportunity.id,
              source_channel: source_channel,
              score_total: opportunity.score_total
            },
            ip_address: ip_address
          )

          { signal: locked_signal, opportunity: opportunity }
        end
      end
    end
  end
end
