module Api
  module V1
    module RevenueOS
      class ApiKeysController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Ecosystem::ApiKey.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          keys = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            api_keys: keys.map { |k| serialize_api_key(k) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          result = ::RevenueOS::Ecosystem::ApiKeyService.issue!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            name: params.require(:name),
            scopes: params.require(:scopes),
            expires_at: params[:expires_at],
            ip_address: request.remote_ip
          )

          render json: {
            api_key: serialize_api_key(result[:api_key]),
            plaintext_key: result[:plaintext_key]
          }, status: 201
        end

        def revoke
          ctx = resolve_workspace_context!
          api_key = ::RevenueOS::Ecosystem::ApiKey.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          revoked = ::RevenueOS::Ecosystem::ApiKeyService.revoke!(
            actor: current_user,
            account: ctx.account,
            api_key: api_key,
            ip_address: request.remote_ip
          )

          render json: { api_key: serialize_api_key(revoked) }, status: 200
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

        def serialize_api_key(k)
          {
            id: k.id,
            name: k.name,
            key_prefix: k.key_prefix,
            scopes: k.scopes,
            status: k.status,
            expires_at: k.expires_at&.iso8601,
            last_used_at: k.last_used_at&.iso8601,
            revoked_at: k.revoked_at&.iso8601,
            created_at: k.created_at&.iso8601
          }
        end
      end
    end
  end
end
