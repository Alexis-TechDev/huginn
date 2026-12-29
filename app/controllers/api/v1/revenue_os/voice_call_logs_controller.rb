module Api
  module V1
    module RevenueOS
      class VoiceCallLogsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Success::VoiceCallLog.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(direction: params[:direction].to_s) if params[:direction].present?
          logs = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            voice_call_logs: logs.map { |l| serialize_log(l) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!

          deal = nil
          if params[:deal_id].present?
            deal = ::RevenueOS::Sales::Deal.find_by!(
              id: params[:deal_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          renewal = nil
          if params[:renewal_id].present?
            renewal = ::RevenueOS::Success::Renewal.find_by!(
              id: params[:renewal_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          consented = ActiveModel::Type::Boolean.new.cast(params[:consent_recorded]) == true
          log = ::RevenueOS::Success::VoiceCallService.record_simulated_call!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            direction: params.require(:direction),
            consent_recorded: consented,
            duration_seconds: Integer(params.require(:duration_seconds)),
            disposition: params.require(:disposition),
            transcript_summary: params.require(:transcript_summary),
            deal: deal,
            renewal: renewal,
            ip_address: request.remote_ip
          )

          render json: { voice_call_log: serialize_log(log) }, status: 201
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

        def serialize_log(l)
          {
            id: l.id,
            deal_id: l.deal_id,
            renewal_id: l.renewal_id,
            direction: l.direction,
            consent_recorded: l.consent_recorded,
            autonomy_level_snapshot: l.autonomy_level_snapshot,
            duration_seconds: l.duration_seconds,
            disposition: l.disposition,
            transcript_summary: l.transcript_summary,
            brain_context_snapshot: l.brain_context_snapshot,
            created_at: l.created_at&.iso8601
          }
        end
      end
    end
  end
end
