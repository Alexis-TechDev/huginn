module Api
  module V1
    module RevenueOS
      class BillingSummariesController < BaseController
        def show
          ctx = resolve_account_context!
          account = ctx.account
          guard = ::RevenueOS::EntitlementGuard.new(account)
          sub = guard.subscription
          plan_version = sub&.plan_version
          currency = plan_version&.currency || 'NGN'

          subscription_payload = if sub && plan_version
            {
              plan_code: plan_version.subscription_plan.code,
              plan_name: plan_version.subscription_plan.name,
              version_number: plan_version.version_number,
              status: sub.status,
              entitled: guard.entitled?,
              billing_cycle: sub.billing_cycle,
              business_limit: plan_version.business_limit,
              workspaces_used: account.businesses.count,
              remaining_workspaces: guard.remaining_workspaces,
              feature_keys: Array(plan_version.feature_keys)
            }
          end

          budgets_payload = account.budget_allocations.order(:id).map do |budget|
            {
              id: budget.id,
              name: budget.name,
              currency: budget.currency,
              limit_minor: budget.limit_minor,
              reserved_minor: budget.reserved_minor,
              spent_minor: budget.spent_minor,
              available_minor: budget.available_minor,
              financial_autonomy_level: budget.financial_autonomy_level,
              status: budget.status
            }
          end

          render json: {
            account: {
              slug: account.slug,
              name: account.name,
              status: account.status
            },
            subscription: subscription_payload,
            credits: {
              currency: currency,
              balance_minor: ::RevenueOS::Finance::Ledger.balance_minor(account: account, currency: currency)
            },
            budgets: budgets_payload
          }, status: 200
        end
      end
    end
  end
end
