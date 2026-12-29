module Api
  module V1
    module RevenueOS
      class RevenueIntelligenceController < BaseController
        def show
          ctx = resolve_workspace_context!
          metrics = ::RevenueOS::Intelligence::MetricsService.compute(
            account: ctx.account,
            business: ctx.business
          )

          render json: {
            workspace_key: ctx.business.key,
            metrics: metrics
          }, status: 200
        end

        private

        def resolve_workspace_context!
          ctx = ::RevenueOS::TenantContext.resolve(
            user: current_user,
            account_slug: params[:account_slug],
            business_key: params[:workspace_key]
          )
          raise ::RevenueOS::TenantContext::UnauthorizedError, 'Workspace access denied' unless ctx

          ::RevenueOS::Current.user = ctx.user
          ::RevenueOS::Current.account = ctx.account
          ::RevenueOS::Current.business = ctx.business
          ctx
        end
      end
    end
  end
end
