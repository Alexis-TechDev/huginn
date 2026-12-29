module RevenueOS
  module Finance
    class LedgerEntry < ActiveRecord::Base
      self.table_name = 'financial_ledger_entries'

      ENTRY_TYPES = %w[credit_grant credit_debit credit_refund credit_expiry adjustment].freeze
      POSITIVE_TYPES = %w[credit_grant credit_refund].freeze
      NEGATIVE_TYPES = %w[credit_debit credit_expiry].freeze
      PROHIBITED_KEY_PATTERN = /pan|card_number|cvv|cvc|pin|password|otp|token|secret/i.freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business', optional: true

      before_validation :scrub_prohibited_metadata

      validates :entry_type, inclusion: { in: ENTRY_TYPES }
      validates :amount_minor, presence: true, numericality: { only_integer: true, other_than: 0 }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :idempotency_key, presence: true, uniqueness: true
      validate :amount_sign_matches_entry_type
      validate :business_belongs_to_customer_account

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Finance::LedgerEntry is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      def self.sanitize_metadata(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), out|
            key_str = k.to_s
            next if PROHIBITED_KEY_PATTERN.match?(key_str)

            out[key_str] = sanitize_metadata(v)
          end
        when Array
          value.map { |item| sanitize_metadata(item) }
        else
          value
        end
      end

      private

      def scrub_prohibited_metadata
        self.metadata = self.class.sanitize_metadata(metadata.is_a?(Hash) ? metadata : {})
      end

      def amount_sign_matches_entry_type
        return if amount_minor.nil?

        if POSITIVE_TYPES.include?(entry_type) && amount_minor <= 0
          errors.add(:amount_minor, "must be positive for #{entry_type}")
        elsif NEGATIVE_TYPES.include?(entry_type) && amount_minor >= 0
          errors.add(:amount_minor, "must be negative for #{entry_type}")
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
