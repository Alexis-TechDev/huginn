module PlatformAdmin
  class BaseController < ApplicationController
    STEP_UP_TTL = 15.minutes

    skip_before_action :authenticate_user!
    before_action :enforce_json_format
    before_action :set_platform_admin_security_headers
    before_action :authenticate_platform_user!
    before_action :require_active_platform_role!
    before_action :require_mfa_step_up!

    rescue_from ::RevenueOS::PlatformAdmin::RoleService::AuthorizationError,
                ::RevenueOS::PlatformAdmin::SupportSessionService::AuthorizationError do |e|
      render json: { error: 'forbidden', message: e.message }, status: 403
    end

    rescue_from ::RevenueOS::PlatformAdmin::TotpService::LockedError do |e|
      render json: { error: 'too_many_requests', message: e.message }, status: 429
    end

    rescue_from ActiveRecord::RecordNotFound do |e|
      render json: { error: 'not_found', message: e.message }, status: 404
    end

    rescue_from ::RevenueOS::PlatformAdmin::TotpService::InvalidStateError,
                ::RevenueOS::PlatformAdmin::RoleService::InvalidStateError,
                ::RevenueOS::PlatformAdmin::SupportSessionService::InvalidStateError,
                ActiveRecord::RecordInvalid,
                ArgumentError,
                ActionController::ParameterMissing do |e|
      render json: { error: 'unprocessable_entity', message: e.message }, status: 422
    end

    private

    def authenticate_user!
      return if user_signed_in?

      set_platform_admin_security_headers
      render json: { error: 'unauthorized', message: 'Authentication required' }, status: 401
    end

    def enforce_json_format
      request.format = :json
    end

    def set_platform_admin_security_headers
      response.headers['Cache-Control'] = 'no-store'
      response.headers['Pragma'] = 'no-cache'
      response.headers['X-Content-Type-Options'] = 'nosniff'
      response.headers['Referrer-Policy'] = 'no-referrer'
      response.headers['Content-Security-Policy'] = "default-src 'none'; frame-ancestors 'none'; base-uri 'none'"
    end

    def authenticate_platform_user!
      return if user_signed_in? && current_user&.active_for_authentication?

      render json: { error: 'unauthorized', message: 'Authentication required' }, status: 401
    end

    def require_active_platform_role!
      @active_platform_roles = ::RevenueOS::PlatformAdmin::Role.active.where(user_id: current_user.id).pluck(:role)
      return if @active_platform_roles.any?

      render json: { error: 'forbidden', message: 'Active PlatformAdmin role required' }, status: 403
    end

    def require_mfa_step_up!
      cred = ::RevenueOS::PlatformAdmin::MfaCredential.find_by(user_id: current_user.id)
      verified_at = session[:platform_admin_verified_at].to_i
      fresh = cred&.enabled? && verified_at > 0 && (Time.current.to_i - verified_at) <= STEP_UP_TTL.to_i
      return if fresh

      render json: {
        error: 'mfa_step_up_required',
        message: 'Fresh Platform Admin TOTP MFA verification is required'
      }, status: 403
    end

    def require_platform_role!(*allowed_roles)
      allowed = allowed_roles.flatten.map(&:to_s)
      return if (@active_platform_roles & allowed).any?

      render json: { error: 'forbidden', message: "Requires one of: #{allowed.join(', ')}" }, status: 403
    end
  end
end
