require 'digest'
require 'json'

module RevenueOS
  module Billing
    class WebhookReconciler
      class PayloadTooLargeError < StandardError; end
      class InvalidPayloadError < StandardError; end

      MAX_BODY_BYTES = 65_536

      def self.process!(provider:, raw_body:, signature:, ip_address: nil)
        body_str = raw_body.to_s.b
        if body_str.bytesize > MAX_BODY_BYTES
          raise PayloadTooLargeError, "Webhook payload exceeds maximum size of #{MAX_BODY_BYTES} bytes"
        end

        adapter = RevenueOS::Billing::PaymentAdapter.for(provider)
        adapter.verify_webhook_signature!(raw_body: body_str, signature: signature)

        payload = parse_payload!(body_str)
        event_id = payload['event_id'].to_s.strip
        event_type = payload['event_type'].to_s.strip
        provider_ref = payload['provider_reference'].to_s.strip
        amount_minor = parse_integer!(payload['amount_minor'], 'amount_minor')
        currency = payload['currency'].to_s.strip.upcase

        if event_id.empty? || event_type.empty? || provider_ref.empty? || currency.empty?
          raise InvalidPayloadError, 'Webhook payload requires event_id, event_type, provider_reference, amount_minor, and currency'
        end

        payload_sha = Digest::SHA256.hexdigest(body_str)

        ActiveRecord::Base.transaction do
          if RevenueOS::Billing::PaymentWebhookEvent.exists?(provider: provider.to_s, event_id: event_id)
            return { status: 'duplicate_ignored', duplicate: true }
          end

          attempt_lookup = RevenueOS::Billing::PaymentAttempt.find_by(provider: provider.to_s, provider_reference: provider_ref)
          raise InvalidPayloadError, 'Unknown payment attempt reference' unless attempt_lookup

          # Canonical lock order: Invoice -> PaymentAttempt
          locked_invoice = RevenueOS::Billing::Invoice.lock('FOR UPDATE').find(attempt_lookup.invoice_id)
          locked_attempt = RevenueOS::Billing::PaymentAttempt.lock('FOR UPDATE').find(attempt_lookup.id)

          unless amount_minor == locked_invoice.total_minor && currency == locked_invoice.currency
            raise InvalidPayloadError, 'Webhook amount_minor or currency does not match invoice'
          end

          outcome = 'ignored_state'
          case event_type
          when 'payment.succeeded'
            if locked_attempt.status == 'pending' && locked_invoice.status == 'issued'
              now = Time.current
              locked_attempt.update!(status: 'succeeded', completed_at: now)
              locked_invoice.update!(status: 'paid', paid_at: now)

              RevenueOS::Finance::Ledger.post!(
                account: locked_invoice.customer_account,
                entry_type: 'credit_grant',
                amount_minor: locked_invoice.total_minor,
                currency: locked_invoice.currency,
                idempotency_key: "billing-webhook:#{provider}:#{event_id}",
                reference: locked_attempt,
                metadata: {
                  invoice_id: locked_invoice.id,
                  payment_attempt_id: locked_attempt.id,
                  provider: provider.to_s
                }
              )

              outcome = 'reconciled'

              RevenueOS::AuditEvent.record!(
                action: 'billing.payment_reconciled',
                account: locked_invoice.customer_account,
                target: locked_invoice,
                metadata: {
                  invoice_id: locked_invoice.id,
                  payment_attempt_id: locked_attempt.id,
                  provider: provider.to_s,
                  event_id: event_id,
                  amount_minor: locked_invoice.total_minor,
                  currency: locked_invoice.currency
                },
                ip_address: ip_address
              )
            end
          when 'payment.failed'
            if locked_attempt.status == 'pending'
              locked_attempt.update!(status: 'failed', completed_at: Time.current)
              outcome = 'failed_payment'

              RevenueOS::AuditEvent.record!(
                action: 'billing.payment_failed',
                account: locked_invoice.customer_account,
                target: locked_attempt,
                metadata: {
                  invoice_id: locked_invoice.id,
                  payment_attempt_id: locked_attempt.id,
                  provider: provider.to_s,
                  event_id: event_id
                },
                ip_address: ip_address
              )
            end
          end

          event_record = RevenueOS::Billing::PaymentWebhookEvent.create!(
            customer_account: locked_invoice.customer_account,
            invoice: locked_invoice,
            payment_attempt: locked_attempt,
            provider: provider.to_s,
            event_id: event_id,
            event_type: event_type,
            payload_sha256: payload_sha,
            signature_verified: true,
            outcome: outcome,
            sanitized_payload: RevenueOS::Billing::PaymentAttempt.sanitize_payload(payload),
            created_at: Time.current
          )

          { status: outcome, duplicate: false, webhook_event_id: event_record.id }
        end
      rescue ActiveRecord::RecordNotUnique
        { status: 'duplicate_ignored', duplicate: true }
      end

      private_class_method def self.parse_payload!(body_str)
        parsed = JSON.parse(body_str)
        raise InvalidPayloadError, 'Webhook payload must be a JSON object' unless parsed.is_a?(Hash)

        parsed
      rescue JSON::ParserError
        raise InvalidPayloadError, 'Invalid JSON webhook payload'
      end

      private_class_method def self.parse_integer!(val, field)
        Integer(val)
      rescue ArgumentError, TypeError
        raise InvalidPayloadError, "#{field} must be an integer"
      end
    end
  end
end
