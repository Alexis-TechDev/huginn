module Api
  module V1
    module RevenueOS
      class ProposalsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Sales::Proposal.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(deal_id: params[:deal_id]) if params[:deal_id].present?
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          proposals = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            proposals: proposals.map { |p| serialize_proposal(p) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to create proposals'
          end

          deal = ::RevenueOS::Sales::Deal.find_by!(
            id: params.require(:deal_id),
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          raw_items = params[:line_items]
          items = if raw_items.is_a?(Array)
            raw_items.map { |it| it.is_a?(ActionController::Parameters) ? it.to_unsafe_h : it }
          else
            []
          end

          proposal = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Sales::Proposal.create!(
              customer_account: ctx.account,
              business: ctx.business,
              deal: deal,
              created_by_user: current_user,
              title: params.require(:title).to_s.strip,
              currency: params[:currency].presence || deal.currency || 'NGN',
              total_minor: params.require(:total_minor).to_i,
              line_items: items,
              terms_summary: params[:terms_summary].presence&.to_s,
              status: 'draft',
              valid_until: params[:valid_until].present? ? Time.zone.parse(params[:valid_until].to_s) : nil
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'proposal.created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                deal_id: deal.id,
                total_minor: created.total_minor,
                currency: created.currency,
                status: created.status
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { proposal: serialize_proposal(proposal) }, status: 201
        end

        def update_status
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to update proposal status'
          end

          next_status = params.require(:status).to_s

          updated = ActiveRecord::Base.transaction do
            prop = ::RevenueOS::Sales::Proposal.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            if ::RevenueOS::Sales::Proposal::TERMINAL_STATUSES.include?(prop.status)
              raise ArgumentError, "Proposal is already in terminal status '#{prop.status}'"
            end

            decided_ts = ::RevenueOS::Sales::Proposal::DECIDED_STATUSES.include?(next_status) ? Time.current : nil
            prop.update!(status: next_status, decided_at: decided_ts)

            ::RevenueOS::AuditEvent.record!(
              action: 'proposal.status_updated',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: prop,
              metadata: {
                deal_id: prop.deal_id,
                status: prop.status,
                total_minor: prop.total_minor
              },
              ip_address: request.remote_ip
            )

            prop
          end

          render json: { proposal: serialize_proposal(updated) }, status: 200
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

        def serialize_proposal(p)
          {
            id: p.id,
            deal_id: p.deal_id,
            title: p.title,
            currency: p.currency,
            total_minor: p.total_minor,
            line_items: p.line_items,
            terms_summary: p.terms_summary,
            status: p.status,
            valid_until: p.valid_until&.iso8601,
            decided_at: p.decided_at&.iso8601,
            created_at: p.created_at&.iso8601
          }
        end
      end
    end
  end
end
