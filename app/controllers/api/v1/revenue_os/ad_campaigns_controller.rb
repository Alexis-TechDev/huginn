module Api
  module V1
    module RevenueOS
      class AdCampaignsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Ads::AdCampaign.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          scope = scope.where(ad_account_id: params[:ad_account_id]) if params[:ad_account_id].present?
          campaigns = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            ad_campaigns: campaigns.map { |c| serialize_ad_campaign(c) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ads::SpendGuardService::AuthorizationError,
                  'Account owner or admin role is required to create ad campaigns'
          end

          ad_account = ::RevenueOS::Ads::AdAccount.find_by!(
            id: params.require(:ad_account_id),
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          budget_allocation = ::RevenueOS::Finance::BudgetAllocation.find_by!(
            id: params.require(:budget_allocation_id),
            customer_account_id: ctx.account.id
          )
          if budget_allocation.business_id.present? && budget_allocation.business_id != ctx.business.id
            raise ActiveRecord::RecordNotFound, 'Budget allocation not found for this workspace'
          end

          marketing_campaign = nil
          if params[:marketing_campaign_id].present?
            marketing_campaign = ::RevenueOS::Marketing::Campaign.find_by!(
              id: params[:marketing_campaign_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          ad_campaign = nil
          ActiveRecord::Base.transaction do
            ad_campaign = ::RevenueOS::Ads::AdCampaign.create!(
              customer_account: ctx.account,
              business: ctx.business,
              ad_account: ad_account,
              budget_allocation: budget_allocation,
              marketing_campaign: marketing_campaign,
              created_by_user: current_user,
              name: params.require(:name).to_s.strip,
              objective: params.require(:objective).to_s,
              currency: (params[:currency].presence || ad_account.currency || 'NGN').to_s.upcase,
              total_budget_minor: Integer(params.require(:total_budget_minor)),
              daily_cap_minor: Integer(params.require(:daily_cap_minor)),
              status: 'draft'
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'ads.campaign_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: ad_campaign,
              metadata: {
                ad_account_id: ad_campaign.ad_account_id,
                budget_allocation_id: ad_campaign.budget_allocation_id,
                objective: ad_campaign.objective,
                total_budget_minor: ad_campaign.total_budget_minor,
                daily_cap_minor: ad_campaign.daily_cap_minor,
                currency: ad_campaign.currency
              },
              ip_address: request.remote_ip
            )
          end

          render json: { ad_campaign: serialize_ad_campaign(ad_campaign) }, status: 201
        end

        def launch
          ctx = resolve_workspace_context!
          ad_campaign = find_workspace_campaign!(ctx)

          explicit_approval = ActiveModel::Type::Boolean.new.cast(params[:explicit_human_approval]) == true
          launched = ::RevenueOS::Ads::SpendGuardService.launch!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            ad_campaign: ad_campaign,
            idempotency_key: params.require(:idempotency_key),
            expected_approval_version: Integer(params.require(:expected_approval_version)),
            explicit_human_approval: explicit_approval,
            ip_address: request.remote_ip
          )

          render json: { ad_campaign: serialize_ad_campaign(launched) }, status: 200
        end

        def reconcile
          ctx = resolve_workspace_context!
          ad_campaign = find_workspace_campaign!(ctx)

          commit_spend = if params.key?(:commit_spend)
                           ActiveModel::Type::Boolean.new.cast(params[:commit_spend]) == true
                         else
                           true
                         end

          reconciled = ::RevenueOS::Ads::SpendGuardService.reconcile_spend!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            ad_campaign: ad_campaign,
            idempotency_key: params.require(:idempotency_key),
            commit_spend: commit_spend,
            ip_address: request.remote_ip
          )

          render json: { ad_campaign: serialize_ad_campaign(reconciled) }, status: 200
        end

        private

        def find_workspace_campaign!(ctx)
          ::RevenueOS::Ads::AdCampaign.find_by!(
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

        def serialize_ad_campaign(c)
          {
            id: c.id,
            ad_account_id: c.ad_account_id,
            budget_allocation_id: c.budget_allocation_id,
            budget_reservation_id: c.budget_reservation_id,
            marketing_campaign_id: c.marketing_campaign_id,
            name: c.name,
            objective: c.objective,
            currency: c.currency,
            total_budget_minor: c.total_budget_minor,
            daily_cap_minor: c.daily_cap_minor,
            spent_minor: c.spent_minor,
            status: c.status,
            launched_at: c.launched_at&.iso8601,
            completed_at: c.completed_at&.iso8601,
            created_at: c.created_at&.iso8601
          }
        end
      end
    end
  end
end
