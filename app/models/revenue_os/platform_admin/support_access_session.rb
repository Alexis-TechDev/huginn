module RevenueOS
  module PlatformAdmin
    class SupportAccessSession < ActiveRecord::Base
      self.table_name = 'support_access_sessions'

      ACCESS_MODES = %w[customer_consented emergency_break_glass].freeze
      STATUSES = %w[pending active expired revoked].freeze
      TERMINAL_STATUSES = %w[expired revoked].freeze
      MAX_TTL_MINUTES = 60

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :target_user, class_name: 'User'
      belongs_to :support_admin_user, class_name: 'User'
      belongs_to :approved_by_user, class_name: 'User', optional: true
      belongs_to :revoked_by_user, class_name: 'User', optional: true

      validates :access_mode, presence: true, inclusion: { in: ACCESS_MODES }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validates :reason, presence: true
      validates :expires_at, presence: true
      validate :reason_length_for_break_glass
      validate :expires_at_within_max_ttl, on: :create
      validate :consented_active_requires_approver

      private

      def reason_length_for_break_glass
        return if reason.nil?

        if access_mode == 'emergency_break_glass' && reason.to_s.strip.length < 20
          errors.add(:reason, 'must be at least 20 characters for emergency_break_glass access')
        end
      end

      def expires_at_within_max_ttl
        return if expires_at.nil?

        now = Time.current
        if expires_at <= now || expires_at > now + MAX_TTL_MINUTES.minutes + 5.seconds
          errors.add(:expires_at, "must be within #{MAX_TTL_MINUTES} minutes of creation")
        end
      end

      def consented_active_requires_approver
        if access_mode == 'customer_consented' && status == 'active' && approved_by_user_id.nil?
          errors.add(:approved_by_user, 'is required before a customer_consented session can be active')
        end
      end
    end
  end
end
