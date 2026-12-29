# frozen_string_literal: true

module PlatformAdmin
  class UsersController < BaseController
    before_action -> { require_platform_role!('super_admin', 'security_admin', 'support_admin') }, only: [:index]
    before_action -> { require_platform_role!('super_admin') }, only: [:create]

    def index
      users = User.order(id: :asc).limit(200)
      roles_by_user = ::RevenueOS::PlatformAdmin::Role.active.where(user_id: users.map(&:id))
                        .group_by(&:user_id)
                        .transform_values { |rows| rows.map(&:role) }

      render json: {
        users: users.map { |u| serialize_user(u, roles_by_user[u.id] || []) }
      }, status: 200
    end

    def create
      password = params.require(:password).to_s
      confirm_immediately = ActiveModel::Type::Boolean.new.cast(params[:confirm_immediately])

      user = User.new(
        username: params.require(:username).to_s.strip,
        email: params.require(:email).to_s.strip,
        password: password,
        password_confirmation: password
      )
      user.requires_no_invitation_code!
      user.confirmed_at = Time.current if confirm_immediately

      ActiveRecord::Base.transaction do
        user.save!
        ::RevenueOS::PlatformAdmin::AuditEntry.record!(
          event_type: 'platform_admin.user.created',
          actor: current_user,
          target: user,
          metadata: {
            target_user_id: user.id,
            confirmed: user.confirmed_at.present?
          }
        )
      end

      render json: { user: serialize_user(user, []) }, status: 201
    end

    private

    def serialize_user(user, active_roles)
      {
        id: user.id,
        username: user.username,
        email: user.email,
        confirmed_at: user.confirmed_at&.iso8601,
        created_at: user.created_at&.iso8601,
        platform_roles: active_roles
      }
    end
  end
end
