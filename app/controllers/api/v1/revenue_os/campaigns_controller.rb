module Api
  module V1
    module RevenueOS
      class CampaignsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Marketing::Campaign.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          campaigns = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            campaigns: campaigns.map { |c| serialize_campaign(c) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to create campaigns'
          end

          campaign = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Marketing::Campaign.create!(
              customer_account: ctx.account,
              business: ctx.business,
              created_by_user: current_user,
              name: params.require(:name).to_s.strip,
              channel: params.require(:channel).to_s,
              objective: params.require(:objective).to_s,
              status: params[:status].presence || 'draft',
              currency: params[:currency].presence || 'NGN',
              budget_minor: (params[:budget_minor].presence || 0).to_i,
              starts_at: params[:starts_at].present? ? Time.zone.parse(params[:starts_at].to_s) : nil,
              ends_at: params[:ends_at].present? ? Time.zone.parse(params[:ends_at].to_s) : nil
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'marketing.campaign_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                channel: created.channel,
                objective: created.objective,
                budget_minor: created.budget_minor,
                currency: created.currency
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { campaign: serialize_campaign(campaign) }, status: 201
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

        def serialize_campaign(c)
          {
            id: c.id,
            name: c.name,
            channel: c.channel,
            objective: c.objective,
            status: c.status,
            currency: c.currency,
            budget_minor: c.budget_minor,
            starts_at: c.starts_at&.iso8601,
            ends_at: c.ends_at&.iso8601,
            created_at: c.created_at&.iso8601
          }
        end
      end
    end
  end
end
