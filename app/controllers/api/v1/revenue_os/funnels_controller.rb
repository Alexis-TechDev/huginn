module Api
  module V1
    module RevenueOS
      class FunnelsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Marketing::Funnel.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          funnels = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            funnels: funnels.map { |f| serialize_funnel(f) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to create funnels'
          end

          target_campaign = nil
          if params[:campaign_id].present?
            target_campaign = ::RevenueOS::Marketing::Campaign.find_by!(
              id: params[:campaign_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          funnel = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Marketing::Funnel.create!(
              customer_account: ctx.account,
              business: ctx.business,
              campaign: target_campaign,
              created_by_user: current_user,
              slug: params.require(:slug).to_s.strip,
              name: params.require(:name).to_s.strip,
              funnel_type: params.require(:funnel_type).to_s,
              headline: params.require(:headline).to_s.strip,
              cta_text: params.require(:cta_text).to_s.strip,
              status: 'draft'
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'marketing.funnel_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                slug: created.slug,
                funnel_type: created.funnel_type,
                campaign_id: created.campaign_id
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { funnel: serialize_funnel(funnel) }, status: 201
        end

        def publish
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to publish funnels'
          end

          published = ActiveRecord::Base.transaction do
            funnel = ::RevenueOS::Marketing::Funnel.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            unless funnel.status == 'draft'
              raise ::RevenueOS::Marketing::LeadCaptureService::InvalidStateError,
                "Only draft funnels can be published (current status: #{funnel.status})"
            end

            funnel.update!(status: 'published', published_at: Time.current)

            ::RevenueOS::AuditEvent.record!(
              action: 'marketing.funnel_published',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: funnel,
              metadata: { slug: funnel.slug },
              ip_address: request.remote_ip
            )

            funnel
          end

          render json: { funnel: serialize_funnel(published) }, status: 200
        end

        def create_submission
          ctx = resolve_workspace_context!
          funnel = ::RevenueOS::Marketing::Funnel.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          result = ::RevenueOS::Marketing::LeadCaptureService.capture!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            funnel: funnel,
            prospect_name: params.require(:prospect_name),
            message: params.require(:message),
            prospect_company: params[:prospect_company].presence,
            prospect_email: params[:prospect_email].presence,
            location_text: params[:location_text].presence,
            ip_address: request.remote_ip
          )

          render json: {
            submission: {
              id: result[:submission].id,
              funnel_id: result[:submission].funnel_id,
              opportunity_id: result[:submission].opportunity_id,
              prospect_name: result[:submission].prospect_name,
              prospect_company: result[:submission].prospect_company,
              prospect_email: result[:submission].prospect_email,
              location_text: result[:submission].location_text,
              created_at: result[:submission].created_at&.iso8601
            },
            opportunity: {
              id: result[:opportunity].id,
              source_channel: result[:opportunity].source_channel,
              title: result[:opportunity].title,
              score_total: result[:opportunity].score_total,
              score_breakdown: result[:opportunity].score_breakdown,
              status: result[:opportunity].status
            }
          }, status: 201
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

        def serialize_funnel(f)
          {
            id: f.id,
            campaign_id: f.campaign_id,
            slug: f.slug,
            name: f.name,
            funnel_type: f.funnel_type,
            headline: f.headline,
            cta_text: f.cta_text,
            status: f.status,
            published_at: f.published_at&.iso8601,
            created_at: f.created_at&.iso8601
          }
        end
      end
    end
  end
end
