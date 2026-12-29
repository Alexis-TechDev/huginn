module RevenueOS
  class AccountSubscription < ActiveRecord::Base
    self.table_name = 'account_subscriptions'

    STATUSES = %w[trial pending active grace expired suspended].freeze
    ENTITLED_STATUSES = %w[trial active grace].freeze
    BILLING_CYCLES = %w[trial monthly annual custom].freeze

    belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', inverse_of: :account_subscriptions
    belongs_to :plan_version, class_name: 'RevenueOS::PlanVersion', inverse_of: :account_subscriptions

    validates :status, inclusion: { in: STATUSES }
    validates :billing_cycle, inclusion: { in: BILLING_CYCLES }
    validates :starts_at, presence: true

    def entitled?(now = Time.current)
      return false unless ENTITLED_STATUSES.include?(status)
      return false unless customer_account&.operational?
      return false if status == 'grace' && grace_ends_at.present? && grace_ends_at <= now
      return false if status != 'grace' && ends_at.present? && ends_at <= now

      true
    end
  end
end
