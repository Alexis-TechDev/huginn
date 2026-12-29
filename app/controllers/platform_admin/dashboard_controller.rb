# frozen_string_literal: true

module PlatformAdmin
  class DashboardController < BaseController
    skip_before_action :enforce_json_format
    skip_before_action :require_mfa_step_up!

    layout 'platform_admin'

    def show
      cred = ::RevenueOS::PlatformAdmin::MfaCredential.find_by(user_id: current_user.id)
      verified_at = session[:platform_admin_verified_at].to_i
      @mfa_enrolled = cred&.enabled? == true
      @mfa_verified = @mfa_enrolled && verified_at > 0 && (Time.current.to_i - verified_at) <= STEP_UP_TTL.to_i
    end

    private

    def set_platform_admin_security_headers
      response.headers['Cache-Control'] = 'no-store'
      response.headers['Pragma'] = 'no-cache'
      response.headers['X-Content-Type-Options'] = 'nosniff'
      response.headers['Referrer-Policy'] = 'no-referrer'
      response.headers['Content-Security-Policy'] =
        "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
    end

    def authenticate_platform_user!
      return if user_signed_in? && current_user&.active_for_authentication?

      if request.format.json?
        render json: { error: 'unauthorized', message: 'Authentication required' }, status: 401
      else
        redirect_to new_user_session_path
      end
    end

    def require_active_platform_role!
      @active_platform_roles = ::RevenueOS::PlatformAdmin::Role.active.where(user_id: current_user.id).pluck(:role)
      return if @active_platform_roles.any?

      if request.format.json?
        render json: { error: 'forbidden', message: 'Active PlatformAdmin role required' }, status: 403
      else
        render plain: 'Forbidden: Active Platform Administration role required.', status: 403
      end
    end
  end
end
