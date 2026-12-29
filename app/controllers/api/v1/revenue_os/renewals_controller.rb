module Api
  module V1
    module RevenueOS
      class RenewalsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Success::Renewal.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          renewals = scope.order(renewal_date: :asc, id: :asc).limit(100)

          render json: {
            renewals: renewals.map { |r| serialize_renewal(r) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Success::ExpansionConverter::AuthorizationError,
                  'Account owner or admin role is required to create renewals'
          end

          deal = ::RevenueOS::Sales::Deal.find_by!(
            id: params.require(:deal_id),
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          renewal_date = Date.iso8601(params.require(:renewal_date).to_s)
          renewal = nil

          ActiveRecord::Base.transaction do
            renewal = ::RevenueOS::Success::Renewal.create!(
              customer_account: ctx.account,
              business: ctx.business,
              deal: deal,
              owner_user: current_user,
              currency: (params[:currency].presence || deal.currency || 'NGN').to_s.upcase,
              contract_value_minor: params.key?(:contract_value_minor) ? Integer(params[:contract_value_minor]) : deal.value_minor,
              health_score: params.key?(:health_score) ? Integer(params[:health_score]) : 75,
              renewal_date: renewal_date,
              status: (params[:status].presence || 'active').to_s
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'success.renewal_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: renewal,
              metadata: {
                deal_id: renewal.deal_id,
                contract_value_minor: renewal.contract_value_minor,
                health_score: renewal.health_score,
                renewal_date: renewal.renewal_date.iso8601,
                status: renewal.status
              },
              ip_address: request.remote_ip
            )
          end

          render json: { renewal: serialize_renewal(renewal) }, status: 201
        end

        def update_status
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Success::ExpansionConverter::AuthorizationError,
                  'Account owner or admin role is required to update renewal status'
          end

          new_status = params.require(:status).to_s
          unless ::RevenueOS::Success::Renewal::STATUSES.include?(new_status)
            raise ArgumentError, "Unsupported renewal status: #{new_status}"
          end

          renewal = nil
          ActiveRecord::Base.transaction do
            locked = ::RevenueOS::Success::Renewal.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )

            if ::RevenueOS::Success::Renewal::TERMINAL_STATUSES.include?(locked.status)
              raise ::RevenueOS::Success::ExpansionConverter::InvalidStateError,
                    "Renewal is already in terminal status '#{locked.status}'"
            end

            previous_status = locked.status
            attrs = { status: new_status }
            attrs[:health_score] = Integer(params[:health_score]) if params.key?(:health_score)
            if ::RevenueOS::Success::Renewal::TERMINAL_STATUSES.include?(new_status)
              attrs[:decided_at] = Time.current
            end

            locked.update!(attrs)

            ::RevenueOS::AuditEvent.record!(
              action: 'success.renewal_status_updated',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: locked,
              metadata: {
                previous_status: previous_status,
                status: locked.status,
                health_score: locked.health_score
              },
              ip_address: request.remote_ip
            )

            renewal = locked
          end

          render json: { renewal: serialize_renewal(renewal) }, status: 200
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

        def serialize_renewal(r)
          {
            id: r.id,
            deal_id: r.deal_id,
            owner_user_id: r.owner_user_id,
            currency: r.currency,
            contract_value_minor: r.contract_value_minor,
            health_score: r.health_score,
            renewal_date: r.renewal_date&.iso8601,
            status: r.status,
            decided_at: r.decided_at&.iso8601,
            created_at: r.created_at&.iso8601
          }
        end
      end
    end
  end
end
