require 'digest'

module RevenueOS
  module Ecosystem
    class ApiKeyAuthenticator
      def self.authenticate(raw_key)
        candidate = raw_key.to_s.strip
        return nil unless candidate.start_with?(RevenueOS::Ecosystem::ApiKeyService::KEY_PREFIX) && candidate.length >= 24

        digest = Digest::SHA256.hexdigest(candidate)
        api_key = RevenueOS::Ecosystem::ApiKey.includes(:customer_account).find_by(token_digest: digest)
        return nil unless api_key
        return nil unless ActiveSupport::SecurityUtils.secure_compare(api_key.token_digest, digest)
        return nil unless api_key.status == 'active'
        return nil if api_key.expires_at.present? && !api_key.expires_at.future?
        return nil unless api_key.customer_account&.operational?

        api_key.update_columns(last_used_at: Time.current)
        api_key
      end
    end
  end
end
