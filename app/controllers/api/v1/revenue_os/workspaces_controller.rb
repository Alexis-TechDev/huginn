module Api
  module V1
    module RevenueOS
      class WorkspacesController < BaseController
        def index
          ctx = resolve_account_context!
          memberships = LeadIntelligence::Membership
            .where(user_id: current_user.id)
            .joins(:business)
            .where(lead_intelligence_businesses: { customer_account_id: ctx.account.id })
            .includes(:business)
            .order('lead_intelligence_businesses.name ASC')

          workspaces = memberships.map do |m|
            serialize_workspace(m.business, role: m.role)
          end

          render json: {
            account: { slug: ctx.account.slug, name: ctx.account.name },
            workspaces: workspaces
          }, status: 200
        end

        def create
          ctx = resolve_account_context!
          result = ::RevenueOS::WorkspaceProvisioner.create!(
            actor: current_user,
            account: ctx.account,
            name: params.require(:name),
            key: params.require(:key),
            category: params[:category].presence || 'general',
            services: params[:services].to_s,
            search_keywords: params[:search_keywords].to_s
          )

          ::RevenueOS::AuditEvent.record!(
            action: 'workspace.created',
            actor: current_user,
            account: ctx.account,
            business: result.business,
            target: result.business,
            metadata: {
              key: result.business.key,
              name: result.business.name,
              category: result.business.category
            },
            ip_address: request.remote_ip
          )

          render json: {
            workspace: serialize_workspace(result.business, role: result.membership.role)
          }, status: 201
        end

        private

        def serialize_workspace(business, role:)
          {
            id: business.id,
            key: business.key,
            name: business.name,
            category: business.category,
            role: role
          }
        end
      end
    end
  end
end
