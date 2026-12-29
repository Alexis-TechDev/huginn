module RevenueOS
  module PlatformAdmin
    class Role < ActiveRecord::Base
      self.table_name = 'platform_admin_roles'

      ROLES = %w[super_admin support_admin finance_admin security_admin].freeze
      STATUSES = %w[active revoked].freeze

      belongs_to :user, class_name: 'User'
      belongs_to :granted_by_user, class_name: 'User', optional: true
      belongs_to :revoked_by_user, class_name: 'User', optional: true

      scope :active, -> { where(status: 'active') }

      validates :role, presence: true, inclusion: { in: ROLES }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :unique_active_grant_per_user_and_role

      private

      def unique_active_grant_per_user_and_role
        return unless status == 'active' && user_id.present? && role.present?

        existing = self.class.active.where(user_id: user_id, role: role)
        existing = existing.where.not(id: id) if persisted?
        if existing.exists?
          errors.add(:role, 'is already actively granted to this user')
        end
      end
    end
  end
end
