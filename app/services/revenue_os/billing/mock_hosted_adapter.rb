require 'openssl'

module RevenueOS
  module Billing
    class MockHostedAdapter < PaymentAdapter
      def create_checkout!(invoice:, attempt:, idempotency_key:)
        PaymentAdapter.ensure_mock_billing_allowed!
        {
          checkout_url: "https://checkout.sandbox.revenueos.invalid/mock/#{attempt.provider_reference}",
          provider_reference: attempt.provider_reference,
          mode: 'sandbox_mock',
          idempotency_key: idempotency_key.to_s
        }
      end

      def verify_webhook_signature!(raw_body:, signature:)
        PaymentAdapter.ensure_mock_billing_allowed!
        secret = ENV['MOCK_BILLING_WEBHOOK_SECRET'].to_s.strip
        raise InvalidSignatureError, 'Webhook signing secret is not configured' if secret.empty?

        provided = signature.to_s.strip
        raise InvalidSignatureError, 'Missing webhook signature' if provided.empty?

        expected = OpenSSL::HMAC.hexdigest('sha256', secret, raw_body.to_s.b)
        unless expected.bytesize == provided.bytesize && ActiveSupport::SecurityUtils.secure_compare(expected, provided)
          raise InvalidSignatureError, 'Invalid webhook HMAC-SHA256 signature'
        end

        true
      end
    end
  end
end
