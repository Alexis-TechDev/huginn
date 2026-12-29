module RevenueOS
  module Ecosystem
    class AgencyLinkService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.link!(actor:, agency_account:, agency_business:, client_business:, access_scope: 'read_only', ip_address: nil)
        agency_ctx = RevenueOS::TenantContext.resolve(
          user: actor,
          account: agency_account,
          business: agency_business
        )
        unless agency_ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required on the agency account'
        end

        unless client_business.is_a?(LeadIntelligence::Business) && client_business.persisted? && client_business.customer_account_id.present?
          raise AuthorizationError, 'Client workspace authorization denied'
        end

        client_account = RevenueOS::CustomerAccount.find_by(id: client_business.customer_account_id)
        client_ctx = client_account && RevenueOS::TenantContext.resolve(
          user: actor,
          account: client_account,
          business: client_business
        )
        unless client_ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required on the client account to attach workspace'
        end

        ActiveRecord::Base.transaction do
          link = RevenueOS::Ecosystem::AgencyClientLink.create!(
            customer_account: agency_ctx.account,
            agency_business: agency_ctx.business,
            client_customer_account: client_ctx.account,
            client_business: client_ctx.business,
            access_scope: access_scope.to_s,
            status: 'active',
            created_by_user: actor
          )

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.agency_client_linked',
            actor: actor,
            account: agency_ctx.account,
            business: agency_ctx.business,
            target: link,
            metadata: {
              client_customer_account_id: client_ctx.account.id,
              client_business_id: client_ctx.business.id,
              access_scope: link.access_scope
            },
            ip_address: ip_address
          )

          link
        end
      end

      def self.revoke!(actor:, agency_account:, link:, ip_address: nil)
        agency_ctx = RevenueOS::TenantContext.resolve(user: actor, account: agency_account)
        unless agency_ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to revoke an agency client link'
        end

        unless link.is_a?(RevenueOS::Ecosystem::AgencyClientLink) && link.persisted?
          raise ArgumentError, 'link must be a persisted AgencyClientLink'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Ecosystem::AgencyClientLink.lock('FOR UPDATE').find(link.id)
          unless locked.customer_account_id == agency_ctx.account.id
            raise AuthorizationError, 'Agency client link does not belong to this agency account'
          end

          unless locked.status == 'active'
            raise InvalidStateError, "Agency client link is already #{locked.status}"
          end

          locked.update!(
            status: 'revoked',
            revoked_by_user: actor,
            revoked_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.agency_client_revoked',
            actor: actor,
            account: agency_ctx.account,
            business: locked.agency_business,
            target: locked,
            metadata: {
              client_customer_account_id: locked.client_customer_account_id,
              client_business_id: locked.client_business_id
            },
            ip_address: ip_address
          )

          locked
        end
      end
    end
  end
end
