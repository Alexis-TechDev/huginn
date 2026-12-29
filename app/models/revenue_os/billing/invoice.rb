module RevenueOS
  module Billing
    class Invoice < ActiveRecord::Base
      self.table_name = 'revenue_os_invoices'

      STATUSES = %w[draft issued paid void refunded].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :account_subscription, class_name: 'RevenueOS::AccountSubscription', optional: true
      belongs_to :created_by_user, class_name: 'User', optional: true
      has_many :payment_attempts, class_name: 'RevenueOS::Billing::PaymentAttempt',
               foreign_key: :invoice_id, dependent: :restrict_with_error, inverse_of: :invoice

      validates :invoice_number, presence: true, length: { maximum: 80 },
                                 uniqueness: { scope: :customer_account_id }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :subtotal_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :tax_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :total_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :total_equals_subtotal_plus_tax
      validate :line_items_valid
      validate :subscription_belongs_to_account

      private

      def total_equals_subtotal_plus_tax
        return if subtotal_minor.nil? || tax_minor.nil? || total_minor.nil?

        if total_minor != subtotal_minor + tax_minor
          errors.add(:total_minor, 'must equal subtotal_minor + tax_minor')
        end
      end

      def line_items_valid
        unless line_items.is_a?(Array) && line_items.all? { |item| item.is_a?(Hash) }
          errors.add(:line_items, 'must be an array of objects')
        end
      end

      def subscription_belongs_to_account
        return if account_subscription_id.nil? || customer_account_id.nil?

        target = account_subscription || RevenueOS::AccountSubscription.find_by(id: account_subscription_id)
        if target.nil? || target.customer_account_id != customer_account_id
          errors.add(:account_subscription, 'must belong to the same customer account')
        end
      end
    end
  end
end
