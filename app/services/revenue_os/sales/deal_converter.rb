module RevenueOS
  module Sales
    class DealConverter
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.convert!(actor:, account:, business:, opportunity:, value_minor: 0, currency: 'NGN', ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to convert opportunities'
        end

        unless opportunity.is_a?(RevenueOS::Discovery::Opportunity) && opportunity.persisted?
          raise ArgumentError, 'opportunity must be a persisted Opportunity'
        end

        unless opportunity.customer_account_id == ctx.account.id && opportunity.business_id == ctx.business.id
          raise AuthorizationError, 'Opportunity does not belong to this workspace'
        end

        ActiveRecord::Base.transaction do
          locked_opp = RevenueOS::Discovery::Opportunity.lock('FOR UPDATE').find(opportunity.id)
          unless locked_opp.status == 'qualified'
            raise InvalidStateError, "Only qualified opportunities can be converted (current status: #{locked_opp.status})"
          end

          deal = RevenueOS::Sales::Deal.create!(
            customer_account: ctx.account,
            business: ctx.business,
            opportunity: locked_opp,
            owner_user: actor,
            title: locked_opp.title,
            prospect_name: locked_opp.prospect_name,
            prospect_company: locked_opp.prospect_company,
            stage: 'discovery',
            currency: currency.to_s.presence || 'NGN',
            value_minor: value_minor.to_i
          )

          locked_opp.update!(status: 'converted')

          RevenueOS::AuditEvent.record!(
            action: 'deal.converted_from_opportunity',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: deal,
            metadata: {
              opportunity_id: locked_opp.id,
              value_minor: deal.value_minor,
              currency: deal.currency,
              stage: deal.stage
            },
            ip_address: ip_address
          )

          deal
        end
      end
    end
  end
end
