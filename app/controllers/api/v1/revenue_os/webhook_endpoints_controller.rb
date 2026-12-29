module Api
  module V1
    module RevenueOS
      class WebhookEndpointsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Ecosystem::WebhookEndpoint.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          endpoints = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            webhook_endpoints: endpoints.map { |e| serialize_endpoint(e) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          result = ::RevenueOS::Ecosystem::WebhookEndpointService.register!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            url: params.require(:url),
            events: params.require(:events),
            ip_address: request.remote_ip
          )

          render json: {
            webhook_endpoint: serialize_endpoint(result[:webhook_endpoint]),
            signing_secret: result[:signing_secret]
          }, status: 201
        end

        def update_status
          ctx = resolve_workspace_context!
          endpoint = ::RevenueOS::Ecosystem::WebhookEndpoint.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          updated = ::RevenueOS::Ecosystem::WebhookEndpointService.update_status!(
            actor: current_user,
            account: ctx.account,
            webhook_endpoint: endpoint,
            status: params.require(:status),
            ip_address: request.remote_ip
          )

          render json: { webhook_endpoint: serialize_endpoint(updated) }, status: 200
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

        def serialize_endpoint(e)
          {
            id: e.id,
            url: e.url,
            signing_secret_prefix: e.signing_secret_prefix,
            events: e.events,
            status: e.status,
            revoked_at: e.revoked_at&.iso8601,
            created_at: e.created_at&.iso8601
          }
        end
      end
    end
  end
end
