module Api
  module V1
    module RevenueOS
      class PaymentWebhooksController < ActionController::API
        before_action :set_no_store

        def receive
          result = ::RevenueOS::Billing::WebhookReconciler.process!(
            provider: params[:provider].to_s,
            raw_body: request.raw_post,
            signature: request.headers['X-Billing-Signature'],
            ip_address: request.remote_ip
          )

          render json: result, status: 200
        rescue ::RevenueOS::Billing::PaymentAdapter::ProviderNotActivatedError => e
          render json: { error: 'service_unavailable', message: e.message }, status: 503
        rescue ::RevenueOS::Billing::PaymentAdapter::InvalidSignatureError => e
          render json: { error: 'unauthorized', message: e.message }, status: 401
        rescue ::RevenueOS::Billing::WebhookReconciler::PayloadTooLargeError => e
          render json: { error: 'payload_too_large', message: e.message }, status: 413
        rescue ::RevenueOS::Billing::WebhookReconciler::InvalidPayloadError, ArgumentError => e
          render json: { error: 'unprocessable_entity', message: e.message }, status: 422
        end

        private

        def set_no_store
          response.headers['Cache-Control'] = 'no-store'
        end
      end
    end
  end
end
