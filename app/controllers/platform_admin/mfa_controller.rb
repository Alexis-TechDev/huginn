module PlatformAdmin
  class MfaController < BaseController
    skip_before_action :require_mfa_step_up!

    def enroll
      result = ::RevenueOS::PlatformAdmin::TotpService.enroll!(user: current_user)
      render json: {
        mfa: {
          enabled: result[:credential].enabled?,
          totp_secret: result[:totp_secret],
          otpauth_uri: result[:otpauth_uri],
          recovery_codes: result[:recovery_codes]
        }
      }, status: 201
    end

    def verify
      verified = ::RevenueOS::PlatformAdmin::TotpService.verify!(
        user: current_user,
        code: params[:code],
        recovery_code: params[:recovery_code]
      )

      unless verified
        render json: { error: 'unauthorized', message: 'Invalid MFA verification code' }, status: 401
        return
      end

      warden_entries = session.to_hash.select { |k, _| k.start_with?('warden.') }
      reset_session
      warden_entries.each { |k, v| session[k] = v }

      now_ts = Time.current.to_i
      session[:platform_admin_verified_at] = now_ts

      render json: {
        mfa: {
          verified: true,
          verified_at: Time.at(now_ts).utc.iso8601,
          expires_at: Time.at(now_ts + STEP_UP_TTL.to_i).utc.iso8601,
          csrf_token: form_authenticity_token
        }
      }, status: 200
    end
  end
end
