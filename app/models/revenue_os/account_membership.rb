module RevenueOS
  class AccountMembership < ActiveRecord::Base
    self.table_name = 'account_memberships'

    ROLES = %w[owner admin member].freeze
    STATUSES = %w[active invited revoked].freeze

    belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', inverse_of: :account_memberships
    belongs_to :user, inverse_of: :account_memberships

    scope :active, -> { where(status: 'active') }

    validates :role, inclusion: { in: ROLES }
    validates :status, inclusion: { in: STATUSES }
    validates :user_id, uniqueness: { scope: :customer_account_id }

    def active?
      status == 'active'
    end

    def can_manage_account?
      active? && %w[owner admin].include?(role)
    end
  end
end
