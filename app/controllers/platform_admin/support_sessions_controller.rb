module PlatformAdmin
  class SupportSessionsController < BaseController
    before_action -> { require_platform_role!('support_admin', 'security_admin', 'super_admin') }, only: [:index, :revoke]
    before_action -> { require_platform_role!('support_admin', 'super_admin') }, only: [:create]

    def index
      scope = ::RevenueOS::PlatformAdmin::SupportAccessSession.order(created_at: :desc, id: :desc)
      scope = scope.where(status: params[:status].to_s) if params[:status].present?
      sessions = scope.limit(100)

      render json: {
        support_sessions: sessions.map { |s| serialize_session(s) }
      }, status: 200
    end

    def create
      account = ::RevenueOS::CustomerAccount.find_by!(slug: params.require(:account_slug).to_s)
      target_user = User.find(params.require(:target_user_id))
      ttl = params.key?(:ttl_minutes) ? Integer(params[:ttl_minutes]) : 30

      record = ::RevenueOS::PlatformAdmin::SupportSessionService.create_session!(
        actor: current_user,
        account: account,
        target_user: target_user,
        access_mode: params.require(:access_mode),
        reason: params.require(:reason),
        ttl_minutes: ttl,
        ip_address: request.remote_ip
      )

      render json: { support_session: serialize_session(record) }, status: 201
    end

    def revoke
      record = ::RevenueOS::PlatformAdmin::SupportAccessSession.find(params[:id])
      revoked = ::RevenueOS::PlatformAdmin::SupportSessionService.revoke!(
        actor: current_user,
        session_record: record,
        ip_address: request.remote_ip
      )

      render json: { support_session: serialize_session(revoked) }, status: 200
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
