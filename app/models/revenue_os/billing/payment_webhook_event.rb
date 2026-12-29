module RevenueOS
  module Billing
    class PaymentWebhookEvent < ActiveRecord::Base
      self.table_name = 'revenue_os_payment_webhook_events'

      PROVIDERS = RevenueOS::Billing::PaymentAttempt::PROVIDERS
      OUTCOMES = %w[reconciled failed_payment ignored_state].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :invoice, class_name: 'RevenueOS::Billing::Invoice'
      belongs_to :payment_attempt, class_name: 'RevenueOS::Billing::PaymentAttempt'

      before_validation :scrub_sanitized_payload

      validates :provider, presence: true, inclusion: { in: PROVIDERS }
      validates :event_id, presence: true, uniqueness: { scope: :provider }
      validates :event_type, presence: true
      validates :payload_sha256, presence: true, format: { with: /\A[0-9a-f]{64}\z/ }
      validates :signature_verified, inclusion: { in: [true] }
      validates :outcome, presence: true, inclusion: { in: OUTCOMES }
      validate :tenant_consistency

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Billing::PaymentWebhookEvent is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      private

      def scrub_sanitized_payload
        self.sanitized_payload = RevenueOS::Billing::PaymentAttempt.sanitize_payload(
          sanitized_payload.is_a?(Hash) ? sanitized_payload : {}
        )
      end

      def tenant_consistency
        return if customer_account_id.nil?

        if invoice_id.present?
          target_inv = invoice || RevenueOS::Billing::Invoice.find_by(id: invoice_id)
          if target_inv.nil? || target_inv.customer_account_id != customer_account_id
            errors.add(:invoice, 'must belong to the same customer account')
          end
        end

        if payment_attempt_id.present?
          target_att = payment_attempt || RevenueOS::Billing::PaymentAttempt.find_by(id: payment_attempt_id)
          if target_att.nil? || target_att.customer_account_id != customer_account_id || target_att.invoice_id != invoice_id
            errors.add(:payment_attempt, 'must match the invoice and customer account')
          end
        end
      end
    end
  end
end
