require 'securerandom'

module RevenueOS
  module Billing
    class CheckoutService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end
      class ProhibitedCardDataError < StandardError; end

      PROHIBITED_CARD_KEY_PATTERN = /\A(card_number|pan|cvv|cvc|pin|otp|expiry|card_expiry|exp_month|exp_year)\z/i.freeze

      def self.initiate_hosted_checkout!(actor:, account:, invoice:, idempotency_key:, provider: 'mock_hosted', raw_params: {}, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to initiate hosted checkout'
        end

        if contains_prohibited_card_keys?(raw_params)
          raise ProhibitedCardDataError, 'Raw payment card data (PAN/CVV/PIN/OTP/expiry) is strictly prohibited; use hosted checkout only'
        end

        adapter = RevenueOS::Billing::PaymentAdapter.for(provider)
        clean_key = idempotency_key.to_s.strip
        raise ArgumentError, 'idempotency_key is required' if clean_key.empty?

        raise ArgumentError, 'invoice must be a persisted Invoice' unless invoice.is_a?(RevenueOS::Billing::Invoice) && invoice.persisted?

        ActiveRecord::Base.transaction do
          locked_invoice = RevenueOS::Billing::Invoice.lock('FOR UPDATE').find(invoice.id)
          unless locked_invoice.customer_account_id == ctx.account.id
            raise AuthorizationError, 'Invoice does not belong to this customer account'
          end

          existing = RevenueOS::Billing::PaymentAttempt.find_by(idempotency_key: clean_key)
          if existing
            if existing.customer_account_id == ctx.account.id && existing.invoice_id == locked_invoice.id && existing.provider == provider.to_s
              return existing
            end
            raise InvalidStateError, 'Idempotency key is already bound to a different invoice or account'
          end

          unless locked_invoice.status == 'issued'
            raise InvalidStateError, "Only issued invoices can initiate checkout (current status: #{locked_invoice.status})"
          end

          provider_ref = "mock_ref_#{SecureRandom.hex(12)}"
          attempt = RevenueOS::Billing::PaymentAttempt.create!(
            customer_account: ctx.account,
            invoice: locked_invoice,
            provider: provider.to_s,
            provider_reference: provider_ref,
            idempotency_key: clean_key,
            currency: locked_invoice.currency,
            amount_minor: locked_invoice.total_minor,
            status: 'pending',
            metadata: { invoice_number: locked_invoice.invoice_number },
            initiated_at: Time.current
          )

          checkout = adapter.create_checkout!(invoice: locked_invoice, attempt: attempt, idempotency_key: clean_key)
          attempt.update!(checkout_url: checkout[:checkout_url])

          RevenueOS::AuditEvent.record!(
            action: 'billing.checkout_initiated',
            actor: actor,
            account: ctx.account,
            target: attempt,
            metadata: {
              invoice_id: locked_invoice.id,
              provider: attempt.provider,
              provider_reference: attempt.provider_reference,
              amount_minor: attempt.amount_minor,
              currency: attempt.currency
            },
            ip_address: ip_address
          )

          attempt
        end
      end

      def self.contains_prohibited_card_keys?(value)
        case value
        when ActionController::Parameters
          contains_prohibited_card_keys?(value.to_unsafe_h)
        when Hash
          value.any? do |k, v|
            PROHIBITED_CARD_KEY_PATTERN.match?(k.to_s) || contains_prohibited_card_keys?(v)
          end
        when Array
          value.any? { |item| contains_prohibited_card_keys?(item) }
        else
          false
        end
      end
    end
  end
end
