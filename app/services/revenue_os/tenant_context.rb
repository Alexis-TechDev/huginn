module RevenueOS
  class TenantContext
    class UnauthorizedError < StandardError; end

    Result = Data.define(:user, :account, :account_membership, :business, :business_membership)

    def self.resolve(user:, account: nil, account_slug: nil, business: nil, business_key: nil)
      return nil unless user.is_a?(User) && user.persisted? && user.active_for_authentication?

      resolved_business = resolve_business(business: business, business_key: business_key)
      return nil if (business || business_key) && resolved_business.nil?

      resolved_account = resolve_account(
        account: account,
        account_slug: account_slug,
        business: resolved_business
      )
      return nil unless resolved_account&.operational?

      account_membership = RevenueOS::AccountMembership.active.find_by(
        customer_account_id: resolved_account.id,
        user_id: user.id
      )
      return nil unless account_membership

      business_membership = nil
      if resolved_business
        return nil unless resolved_business.customer_account_id == resolved_account.id

        business_membership = LeadIntelligence::Membership.find_by(
          business_id: resolved_business.id,
          user_id: user.id
        )
        return nil unless business_membership
      end

      Result.new(
        user: user,
        account: resolved_account,
        account_membership: account_membership,
        business: resolved_business,
        business_membership: business_membership
      )
    end

    def self.with_context!(**kwargs)
      ctx = resolve(**kwargs)
      raise UnauthorizedError, 'Unauthorized tenant context' unless ctx

      RevenueOS::Current.set(user: ctx.user, account: ctx.account, business: ctx.business) do
        yield ctx
      end
    end

    private_class_method def self.resolve_business(business:, business_key:)
      if business
        return nil unless business.is_a?(LeadIntelligence::Business) && business.persisted?
        return nil if business_key.present? && business.key != business_key.to_s

        business
      elsif business_key.present?
        LeadIntelligence::Business.find_by(key: business_key.to_s)
      end
    end

    private_class_method def self.resolve_account(account:, account_slug:, business:)
      if account
        return nil unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?
        return nil if account_slug.present? && account.slug != account_slug.to_s

        account
      elsif account_slug.present?
        RevenueOS::CustomerAccount.find_by(slug: account_slug.to_s)
      elsif business&.customer_account_id.present?
        RevenueOS::CustomerAccount.find_by(id: business.customer_account_id)
      end
    end
  end
end
