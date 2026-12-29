module Api
  module V1
    module RevenueOS
      class AccountsController < BaseController
        def index
          memberships = ::RevenueOS::AccountMembership
            .active
            .where(user_id: current_user.id)
            .joins(:customer_account)
            .merge(::RevenueOS::CustomerAccount.operational)
            .includes(customer_account: :businesses)
            .order('customer_accounts.name ASC')

          authorized_business_ids = LeadIntelligence::Membership
            .where(user_id: current_user.id)
            .pluck(:business_id)
            .to_set

          accounts = memberships.map do |membership|
            account = membership.customer_account
            {
              id: account.id,
              slug: account.slug,
              name: account.name,
              status: account.status,
              role: membership.role,
              workspace_count: account.businesses.count { |b| authorized_business_ids.include?(b.id) }
            }
          end

          render json: { accounts: accounts }, status: 200
        end
      end
    end
  end
end
