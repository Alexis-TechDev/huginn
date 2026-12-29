module Api
  module V1
    module RevenueOS
      class DealsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Sales::Deal
            .where(customer_account_id: ctx.account.id, business_id: ctx.business.id)
            .includes(:engagement_notes)

          scope = scope.where(stage: params[:stage].to_s) if params[:stage].present?
          deals = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            deals: deals.map { |deal| serialize_deal(deal) }
          }, status: 200
        end

        def convert_opportunity
          ctx = resolve_workspace_context!
          opportunity = ::RevenueOS::Discovery::Opportunity.find_by!(
            id: params.require(:opportunity_id),
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          deal = ::RevenueOS::Sales::DealConverter.convert!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            opportunity: opportunity,
            value_minor: params[:value_minor].to_i,
            currency: params[:currency].presence || 'NGN',
            ip_address: request.remote_ip
          )

          render json: { deal: serialize_deal(deal) }, status: 201
        end

        def update_stage
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to update deal stage'
          end

          next_stage = params.require(:stage).to_s
          updated = ActiveRecord::Base.transaction do
            deal = ::RevenueOS::Sales::Deal.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            closed_ts = ::RevenueOS::Sales::Deal::CLOSED_STAGES.include?(next_stage) ? Time.current : nil
            deal.update!(stage: next_stage, closed_at: closed_ts)

            ::RevenueOS::AuditEvent.record!(
              action: 'deal.stage_updated',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: deal,
              metadata: {
                stage: deal.stage,
                value_minor: deal.value_minor,
                currency: deal.currency
              },
              ip_address: request.remote_ip
            )

            deal
          end

          render json: { deal: serialize_deal(updated) }, status: 200
        end

        def create_note
          ctx = resolve_workspace_context!
          deal = ::RevenueOS::Sales::Deal.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          note = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Sales::EngagementNote.create!(
              customer_account: ctx.account,
              business: ctx.business,
              deal: deal,
              author_user: current_user,
              note_type: params.require(:note_type).to_s,
              body: params.require(:body).to_s,
              created_at: Time.current
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'deal.note_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                deal_id: deal.id,
                note_type: created.note_type
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { note: serialize_note(note) }, status: 201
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

        def serialize_deal(deal)
          {
            id: deal.id,
            opportunity_id: deal.opportunity_id,
            title: deal.title,
            prospect_name: deal.prospect_name,
            prospect_company: deal.prospect_company,
            stage: deal.stage,
            currency: deal.currency,
            value_minor: deal.value_minor,
            closed_at: deal.closed_at&.iso8601,
            notes: deal.engagement_notes.sort_by(&:created_at).map { |n| serialize_note(n) },
            created_at: deal.created_at&.iso8601
          }
        end

        def serialize_note(note)
          {
            id: note.id,
            deal_id: note.deal_id,
            note_type: note.note_type,
            body: note.body,
            author_user_id: note.author_user_id,
            created_at: note.created_at&.iso8601
          }
        end
      end
    end
  end
end
