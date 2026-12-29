module RevenueOS
  module Billing
    class ReconciliationRun < ActiveRecord::Base
      self.table_name = 'revenue_os_reconciliation_runs'

      STATUSES = %w[matched discrepancy_detected].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :created_by_user, class_name: 'User', optional: true

      validates :status, presence: true, inclusion: { in: STATUSES }
      validates :invoices_paid_count, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :invoices_paid_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :ledger_payment_credits_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :discrepancy_minor, presence: true, numericality: { only_integer: true }

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Billing::ReconciliationRun is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end
    end
  end
end
