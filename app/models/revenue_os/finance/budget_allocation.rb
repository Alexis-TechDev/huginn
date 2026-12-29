module RevenueOS
  module Finance
    class BudgetAllocation < ActiveRecord::Base
      self.table_name = 'budget_allocations'

      AUTONOMY_LEVELS = %w[F0 F1 F2 F3 F4 F5].freeze
      STATUSES = %w[active paused exhausted closed].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', inverse_of: :budget_allocations
      belongs_to :business, class_name: 'LeadIntelligence::Business', optional: true
      has_many :budget_reservations, class_name: 'RevenueOS::Finance::BudgetReservation',
               foreign_key: :budget_allocation_id, dependent: :restrict_with_error, inverse_of: :budget_allocation

      validates :name, presence: true, length: { maximum: 150 }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :limit_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :reserved_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :spent_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :financial_autonomy_level, inclusion: { in: AUTONOMY_LEVELS }
      validates :approval_version, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
      validates :status, inclusion: { in: STATUSES }
      validate :within_ceiling
      validate :business_belongs_to_customer_account

      def available_minor
        limit_minor - reserved_minor - spent_minor
      end

      private

      def within_ceiling
        return if limit_minor.nil? || reserved_minor.nil? || spent_minor.nil?

        if reserved_minor + spent_minor > limit_minor
          errors.add(:base, 'reserved_minor + spent_minor cannot exceed limit_minor')
        end
      end

      def business_belongs_to_customer_account
        return if business_id.nil?

        target = business || LeadIntelligence::Business.find_by(id: business_id)
        if target.nil? || target.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end
      end
    end
  end
end
