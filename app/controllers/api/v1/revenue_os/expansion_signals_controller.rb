module Api
  module V1
    module RevenueOS
      class ExpansionSignalsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Success::ExpansionSignal.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(signal_type: params[:signal_type].to_s) if params[:signal_type].present?
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          signals = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            expansion_signals: signals.map { |s| serialize_signal(s) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          renewal = nil
          if params[:renewal_id].present?
            renewal = ::RevenueOS::Success::Renewal.find_by!(
              id: params[:renewal_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          signal = nil
          ActiveRecord::Base.transaction do
            signal = ::RevenueOS::Success::ExpansionSignal.create!(
              customer_account: ctx.account,
              business: ctx.business,
              renewal: renewal,
              created_by_user: current_user,
              signal_type: params.require(:signal_type).to_s,
              title: params.require(:title).to_s.strip,
              prospect_name: params[:prospect_name].presence&.to_s&.strip,
              prospect_company: params[:prospect_company].presence&.to_s&.strip,
              location_text: params[:location_text].presence&.to_s&.strip,
              signal_text: params.require(:signal_text).to_s.strip,
              estimated_value_minor: params.key?(:estimated_value_minor) ? Integer(params[:estimated_value_minor]) : 0,
              status: 'open'
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'success.expansion_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: signal,
              metadata: {
                signal_type: signal.signal_type,
                renewal_id: signal.renewal_id,
                estimated_value_minor: signal.estimated_value_minor
              },
              ip_address: request.remote_ip
            )
          end

          render json: { expansion_signal: serialize_signal(signal) }, status: 201
        end

        def convert
          ctx = resolve_workspace_context!
          signal = find_workspace_signal!(ctx)
          result = ::RevenueOS::Success::ExpansionConverter.convert_to_opportunity!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            signal: signal,
            ip_address: request.remote_ip
          )

          opp = result[:opportunity]
          render json: {
            expansion_signal: serialize_signal(result[:signal]),
            opportunity: {
              id: opp.id,
              source_channel: opp.source_channel,
              title: opp.title,
              score_total: opp.score_total,
              status: opp.status
            }
          }, status: 201
        end

        def dismiss
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Success::ExpansionConverter::AuthorizationError,
                  'Account owner or admin role is required to dismiss expansion signals'
          end

          signal = nil
          ActiveRecord::Base.transaction do
            locked = ::RevenueOS::Success::ExpansionSignal.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )

            unless locked.status == 'open'
              raise ::RevenueOS::Success::ExpansionConverter::InvalidStateError,
                    "Only open expansion signals can be dismissed (current status: #{locked.status})"
            end

            locked.update!(status: 'dismissed')

            ::RevenueOS::AuditEvent.record!(
              action: 'success.expansion_dismissed',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: locked,
              metadata: { signal_type: locked.signal_type },
              ip_address: request.remote_ip
            )

            signal = locked
          end

          render json: { expansion_signal: serialize_signal(signal) }, status: 200
        end

        private

        def find_workspace_signal!(ctx)
          ::RevenueOS::Success::ExpansionSignal.find_by!(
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

        def serialize_signal(s)
          {
            id: s.id,
            renewal_id: s.renewal_id,
            opportunity_id: s.opportunity_id,
            signal_type: s.signal_type,
            title: s.title,
            prospect_name: s.prospect_name,
            prospect_company: s.prospect_company,
            location_text: s.location_text,
            signal_text: s.signal_text,
            estimated_value_minor: s.estimated_value_minor,
            status: s.status,
            created_at: s.created_at&.iso8601
          }
        end
      end
    end
  end
end
