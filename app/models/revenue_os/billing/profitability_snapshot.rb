module RevenueOS
  module Billing
    class ProfitabilitySnapshot < ActiveRecord::Base
      self.table_name = 'revenue_os_profitability_snapshots'

      POLICY_STATUSES = %w[healthy warning throttled].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'

      validates :period_key, presence: true, length: { maximum: 32 }, uniqueness: { scope: :customer_account_id }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :revenue_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :cost_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :gross_profit_minor, presence: true, numericality: { only_integer: true }
      validates :margin_bps, presence: true, numericality: { only_integer: true }
      validates :policy_status, presence: true, inclusion: { in: POLICY_STATUSES }
    end
  end
end
