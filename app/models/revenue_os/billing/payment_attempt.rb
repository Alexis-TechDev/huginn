module RevenueOS
  module Billing
    class PaymentAttempt < ActiveRecord::Base
      self.table_name = 'revenue_os_payment_attempts'

      PROVIDERS = %w[mock_hosted paystack flutterwave].freeze
      STATUSES = %w[pending succeeded failed cancelled].freeze
      SENSITIVE_KEY_PATTERN = /pan|card_number|cvv|cvc|pin|otp|secret|token|authorization/i.freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :invoice, class_name: 'RevenueOS::Billing::Invoice', inverse_of: :payment_attempts

      before_validation :scrub_metadata

      validates :provider, presence: true, inclusion: { in: PROVIDERS }
      validates :provider_reference, presence: true, uniqueness: true, length: { maximum: 150 }
      validates :idempotency_key, presence: true, uniqueness: true, length: { maximum: 150 }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :amount_minor, presence: true, numericality: { only_integer: true, greater_than: 0 }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validates :initiated_at, presence: true
      validate :invoice_belongs_to_account

      def self.sanitize_payload(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), out|
            key_str = k.to_s
            next if SENSITIVE_KEY_PATTERN.match?(key_str)

            out[key_str] = sanitize_payload(v)
          end
        when Array
          value.map { |item| sanitize_payload(item) }
        else
          value
        end
      end

      private

      def scrub_metadata
        self.metadata = self.class.sanitize_payload(metadata.is_a?(Hash) ? metadata : {})
      end

      def invoice_belongs_to_account
        return if invoice_id.nil? || customer_account_id.nil?

        target = invoice || RevenueOS::Billing::Invoice.find_by(id: invoice_id)
        if target.nil? || target.customer_account_id != customer_account_id
          errors.add(:invoice, 'must belong to the same customer account')
        end
      end
    end
  end
end
