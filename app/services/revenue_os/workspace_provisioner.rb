module RevenueOS
  class WorkspaceProvisioner
    class AuthorizationError < StandardError; end

    Result = Data.define(:business, :membership)

    def self.create!(actor:, account:, name:, key:, category: 'general', services: '', search_keywords: '')
      authorize_actor!(actor: actor, account: account)

      ActiveRecord::Base.transaction do
        locked_account = RevenueOS::CustomerAccount.lock.find(account.id)
        authorize_actor!(actor: actor, account: locked_account)

        if locked_account.account_subscriptions.exists?
          guard = RevenueOS::EntitlementGuard.new(locked_account)
          unless guard.entitled?
            raise RevenueOS::EntitlementGuard::SubscriptionInactiveError,
              'Account subscription is not active or entitled to provision workspaces'
          end
          unless guard.can_create_workspace?
            raise RevenueOS::EntitlementGuard::LimitExceededError,
              'Account has reached its subscription workspace limit'
          end
        end

        business = LeadIntelligence::Business.create!(
          customer_account: locked_account,
          key: key.to_s.strip,
          name: name.to_s.strip,
          category: category.to_s.strip.presence || 'general',
          services: services.to_s,
          search_keywords: search_keywords.to_s
        )

        membership = LeadIntelligence::Membership.create!(
          user: actor,
          business: business,
          role: 'owner'
        )

        Result.new(business: business, membership: membership)
      end
    end

    private_class_method def self.authorize_actor!(actor:, account:)
      unless actor.is_a?(User) && actor.persisted? && actor.active_for_authentication?
        raise AuthorizationError, 'Actor must be an active user'
      end

      unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted? && account.operational?
        raise AuthorizationError, 'Customer account must be operational'
      end

      membership = RevenueOS::AccountMembership.active.find_by(
        customer_account_id: account.id,
        user_id: actor.id
      )
      unless membership&.can_manage_account?
        raise AuthorizationError, 'Actor is not authorized to provision workspaces for this account'
      end
    end
  end
end
