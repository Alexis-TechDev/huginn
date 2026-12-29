module Api
  module V1
    module RevenueOS
      class ContentAssetsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Marketing::ContentAsset.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          scope = scope.where(content_type: params[:content_type].to_s) if params[:content_type].present?
          assets = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            content_assets: assets.map { |a| serialize_asset(a) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          target_campaign = nil
          if params[:campaign_id].present?
            target_campaign = ::RevenueOS::Marketing::Campaign.find_by!(
              id: params[:campaign_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          asset = ::RevenueOS::Marketing::ContentStudioService.generate_draft!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            content_type: params.require(:content_type),
            channel: params.require(:channel),
            topic: params.require(:topic),
            campaign: target_campaign,
            ip_address: request.remote_ip
          )

          render json: { content_asset: serialize_asset(asset) }, status: 201
        end

        def approve
          ctx = resolve_workspace_context!
          asset = find_workspace_asset!(ctx)
          approved = ::RevenueOS::Marketing::ContentStudioService.approve!(
            actor: current_user,
            asset: asset,
            ip_address: request.remote_ip
          )
          render json: { content_asset: serialize_asset(approved) }, status: 200
        end

        def schedule
          ctx = resolve_workspace_context!
          asset = find_workspace_asset!(ctx)
          scheduled = ::RevenueOS::Marketing::ContentStudioService.schedule!(
            actor: current_user,
            asset: asset,
            scheduled_for: params.require(:scheduled_for),
            ip_address: request.remote_ip
          )
          render json: { content_asset: serialize_asset(scheduled) }, status: 200
        end

        private

        def find_workspace_asset!(ctx)
          ::RevenueOS::Marketing::ContentAsset.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
        end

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

        def serialize_asset(a)
          {
            id: a.id,
            campaign_id: a.campaign_id,
            content_type: a.content_type,
            channel: a.channel,
            title: a.title,
            body: a.body,
            status: a.status,
            brain_context_snapshot: a.brain_context_snapshot,
            approved_by_user_id: a.approved_by_user_id,
            approved_at: a.approved_at&.iso8601,
            scheduled_for: a.scheduled_for&.iso8601,
            created_at: a.created_at&.iso8601
          }
        end
      end
    end
  end
end
