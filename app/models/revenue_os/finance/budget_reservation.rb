module RevenueOS
  module Finance
    class BudgetReservation < ActiveRecord::Base
      self.table_name = 'budget_reservations'

      STATUSES = %w[reserved committed released expired].freeze

      belongs_to :budget_allocation, class_name: 'RevenueOS::Finance::BudgetAllocation', inverse_of: :budget_reservations
      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'

      validates :amount_minor, presence: true, numericality: { only_integer: true, greater_than: 0 }
      validates :approval_version, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
      validates :idempotency_key, presence: true, uniqueness: true
      validates :status, inclusion: { in: STATUSES }
      validate :budget_belongs_to_customer_account

      private

      def budget_belongs_to_customer_account
        return if budget_allocation_id.nil?

        target = budget_allocation || RevenueOS::Finance::BudgetAllocation.find_by(id: budget_allocation_id)
        if target.nil? || target.customer_account_id != customer_account_id
          errors.add(:budget_allocation, 'must belong to the same customer account')
        end
      end
    end
  end
end
