module PlatformAdmin
  class RolesController < BaseController
    before_action -> { require_platform_role!('super_admin', 'security_admin') }, only: [:index]
    before_action -> { require_platform_role!('super_admin') }, only: [:create, :revoke]

    def index
      roles = ::RevenueOS::PlatformAdmin::Role.order(created_at: :desc, id: :desc).limit(100)
      render json: { roles: roles.map { |r| serialize_role(r) } }, status: 200
    end

    def create
      target_user = User.find(params.require(:user_id))
      record = ::RevenueOS::PlatformAdmin::RoleService.grant!(
        actor: current_user,
        target_user: target_user,
        role: params.require(:role)
      )
      render json: { role: serialize_role(record) }, status: 201
    end

    def revoke
      role_record = ::RevenueOS::PlatformAdmin::Role.find(params[:id])
      revoked = ::RevenueOS::PlatformAdmin::RoleService.revoke!(
        actor: current_user,
        role_record: role_record
      )
      render json: { role: serialize_role(revoked) }, status: 200
    end

    private

    def serialize_role(r)
      {
        id: r.id,
        user_id: r.user_id,
        role: r.role,
        status: r.status,
        granted_by_user_id: r.granted_by_user_id,
        revoked_by_user_id: r.revoked_by_user_id,
        revoked_at: r.revoked_at&.iso8601,
        created_at: r.created_at&.iso8601
      }
    end
  end
end
