module Api
  module V1
    module RevenueOS
      class AdAccountsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Ads::AdAccount.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(platform: params[:platform].to_s) if params[:platform].present?
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          accounts = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            ad_accounts: accounts.map { |a| serialize_ad_account(a) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ads::SpendGuardService::AuthorizationError,
                  'Account owner or admin role is required to connect ad accounts'
          end

          ad_account = nil
          ActiveRecord::Base.transaction do
            ad_account = ::RevenueOS::Ads::AdAccount.create!(
              customer_account: ctx.account,
              business: ctx.business,
              platform: params.require(:platform).to_s,
              external_account_id: params.require(:external_account_id).to_s.strip,
              account_name: params.require(:account_name).to_s.strip,
              currency: (params[:currency].presence || 'NGN').to_s.upcase,
              status: (params[:status].presence || 'connected').to_s
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'ads.account_connected',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: ad_account,
              metadata: {
                platform: ad_account.platform,
                external_account_id: ad_account.external_account_id,
                currency: ad_account.currency,
                status: ad_account.status
              },
              ip_address: request.remote_ip
            )
          end

          render json: { ad_account: serialize_ad_account(ad_account) }, status: 201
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

        def serialize_ad_account(a)
          {
            id: a.id,
            platform: a.platform,
            external_account_id: a.external_account_id,
            account_name: a.account_name,
            currency: a.currency,
            status: a.status,
            created_at: a.created_at&.iso8601
          }
        end
      end
    end
  end
end
