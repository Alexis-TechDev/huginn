module RevenueOS
  module PlatformAdmin
    class MfaCredential < ActiveRecord::Base
      self.table_name = 'platform_admin_mfa_credentials'

      DIGEST_FORMAT = /\A[0-9a-f]{64}\z/.freeze

      belongs_to :user, class_name: 'User'

      validates :user_id, uniqueness: true
      validates :encrypted_totp_secret, presence: true
      validates :failed_attempts, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validate :recovery_code_digests_valid

      def enabled?
        enabled_at.present?
      end

      def locked?(now = Time.current)
        locked_until.present? && locked_until > now
      end

      private

      def recovery_code_digests_valid
        unless recovery_code_digests.is_a?(Array) &&
               recovery_code_digests.all? { |d| d.is_a?(String) && DIGEST_FORMAT.match?(d) }
          errors.add(:recovery_code_digests, 'must be an array of 64-char hex SHA-256 digests')
        end
      end
    end
  end
end
