module Api
  module V1
    module RevenueOS
      class AgencyClientsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Ecosystem::AgencyClientLink.includes(:client_business, :client_customer_account).where(
            customer_account_id: ctx.account.id,
            agency_business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          links = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            agency_clients: links.map { |l| serialize_link(l) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          client_business = if params[:client_business_id].present?
                              LeadIntelligence::Business.find_by(id: params[:client_business_id])
                            elsif params[:client_workspace_key].present?
                              LeadIntelligence::Business.find_by(key: params[:client_workspace_key].to_s)
                            end

          link = ::RevenueOS::Ecosystem::AgencyLinkService.link!(
            actor: current_user,
            agency_account: ctx.account,
            agency_business: ctx.business,
            client_business: client_business,
            access_scope: params[:access_scope].presence || 'read_only',
            ip_address: request.remote_ip
          )

          render json: { agency_client: serialize_link(link) }, status: 201
        end

        def revoke
          ctx = resolve_workspace_context!
          link = ::RevenueOS::Ecosystem::AgencyClientLink.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            agency_business_id: ctx.business.id
          )
          revoked = ::RevenueOS::Ecosystem::AgencyLinkService.revoke!(
            actor: current_user,
            agency_account: ctx.account,
            link: link,
            ip_address: request.remote_ip
          )

          render json: { agency_client: serialize_link(revoked) }, status: 200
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

        def serialize_link(l)
          {
            id: l.id,
            agency_business_id: l.agency_business_id,
            client_customer_account_id: l.client_customer_account_id,
            client_business_id: l.client_business_id,
            client_workspace_key: l.client_business&.key,
            client_workspace_name: l.client_business&.name,
            access_scope: l.access_scope,
            status: l.status,
            revoked_at: l.revoked_at&.iso8601,
            created_at: l.created_at&.iso8601
          }
        end
      end
    end
  end
end
