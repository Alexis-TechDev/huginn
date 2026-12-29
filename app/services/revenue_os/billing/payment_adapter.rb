module RevenueOS
  module Billing
    class PaymentAdapter
      class ProviderNotActivatedError < StandardError; end
      class InvalidSignatureError < StandardError; end

      def self.ensure_mock_billing_allowed!
        if Rails.env.production? && ENV['REVENUEOS_ALLOW_MOCK_BILLING'] != 'true'
          raise ProviderNotActivatedError, "Payment provider 'mock_hosted' is disabled in production"
        end
      end

      def self.for(provider)
        case provider.to_s
        when 'mock_hosted'
          ensure_mock_billing_allowed!
          RevenueOS::Billing::MockHostedAdapter.new
        when 'paystack', 'flutterwave'
          raise ProviderNotActivatedError, "Payment provider '#{provider}' is a candidate only and is not activated in this environment"
        else
          raise ArgumentError, "Unsupported payment provider: #{provider}"
        end
      end

      def create_checkout!(invoice:, attempt:, idempotency_key:)
        raise NotImplementedError
      end

      def verify_webhook_signature!(raw_body:, signature:)
        raise NotImplementedError
      end
    end
  end
end
