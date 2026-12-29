module Api
  module V1
    module RevenueOS
      class SupportAccessSessionsController < BaseController
        def index
          ctx = resolve_account_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::PlatformAdmin::SupportSessionService::AuthorizationError,
                  'Account owner or admin role is required to view support access sessions'
          end

          sessions = ::RevenueOS::PlatformAdmin::SupportAccessSession
            .where(customer_account_id: ctx.account.id)
            .order(created_at: :desc, id: :desc)
            .limit(100)

          render json: {
            support_access_sessions: sessions.map { |s| serialize_session(s) }
          }, status: 200
        end

        def approve
          ctx = resolve_account_context!
          record = ::RevenueOS::PlatformAdmin::SupportAccessSession.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id
          )
          approved = ::RevenueOS::PlatformAdmin::SupportSessionService.approve_by_customer!(
            actor: current_user,
            account: ctx.account,
            session_record: record,
            ip_address: request.remote_ip
          )

          render json: { support_access_session: serialize_session(approved) }, status: 200
        end

        def revoke
          ctx = resolve_account_context!
          unless ctx.account_membership&.role == 'owner'
            raise ::RevenueOS::PlatformAdmin::SupportSessionService::AuthorizationError,
                  'Account owner role is required to revoke support access sessions'
          end

          record = ::RevenueOS::PlatformAdmin::SupportAccessSession.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id
          )
          revoked = ::RevenueOS::PlatformAdmin::SupportSessionService.revoke!(
            actor: current_user,
            session_record: record,
            account: ctx.account,
            ip_address: request.remote_ip
          )

          render json: { support_access_session: serialize_session(revoked) }, status: 200
        end

        private

        def serialize_session(s)
          {
            id: s.id,
            customer_account_id: s.customer_account_id,
            target_user_id: s.target_user_id,
            support_admin_user_id: s.support_admin_user_id,
            approved_by_user_id: s.approved_by_user_id,
            access_mode: s.access_mode,
            reason: s.reason,
            status: s.status,
            expires_at: s.expires_at&.iso8601,
            activated_at: s.activated_at&.iso8601,
            revoked_by_user_id: s.revoked_by_user_id,
            revoked_at: s.revoked_at&.iso8601,
            created_at: s.created_at&.iso8601
          }
        end
      end
    end
  end
end
