module Api
  module V1
    module RevenueOS
      class BaseController < ApplicationController
        skip_before_action :authenticate_user!
        before_action :enforce_json_format
        before_action :prevent_caching
        before_action :authenticate_api_user!
        around_action :reset_revenue_os_current

        rescue_from ::RevenueOS::TenantContext::UnauthorizedError,
                    ::RevenueOS::WorkspaceProvisioner::AuthorizationError,
                    ::RevenueOS::InvitationService::AuthorizationError,
                    ::RevenueOS::AI::TaskRunner::AuthorizationError,
                    ::RevenueOS::Sales::DealConverter::AuthorizationError,
                    ::RevenueOS::Marketing::ContentStudioService::AuthorizationError,
                    ::RevenueOS::Ads::SpendGuardService::AuthorizationError,
                    ::RevenueOS::Finance::SpendingGuard::AuthorizationError,
                    ::RevenueOS::Intelligence::MetricsService::AuthorizationError,
                    ::RevenueOS::Success::ExpansionConverter::AuthorizationError,
                    ::RevenueOS::Success::VoiceCallService::AuthorizationError,
                    ::RevenueOS::Ecosystem::AgencyLinkService::AuthorizationError,
                    ::RevenueOS::Ecosystem::ApiKeyService::AuthorizationError,
                    ::RevenueOS::Ecosystem::WebhookEndpointService::AuthorizationError,
                    ::RevenueOS::PlatformAdmin::SupportSessionService::AuthorizationError,
                    ::RevenueOS::Billing::InvoiceService::AuthorizationError,
                    ::RevenueOS::Billing::CheckoutService::AuthorizationError,
                    ::RevenueOS::Billing::ReconciliationService::AuthorizationError do |e|
          render json: { error: 'forbidden', message: e.message }, status: 403
        end

        rescue_from ActiveRecord::RecordNotFound do |e|
          render json: { error: 'not_found', message: e.message }, status: 404
        end

        rescue_from ::RevenueOS::InvitationService::InvalidTokenError,
                    ::RevenueOS::AI::TaskRunner::InvalidStateError,
                    ::RevenueOS::Sales::DealConverter::InvalidStateError,
                    ::RevenueOS::Marketing::LeadCaptureService::InvalidStateError,
                    ::RevenueOS::Marketing::ContentStudioService::InvalidStateError,
                    ::RevenueOS::Ads::SpendGuardService::InvalidStateError,
                    ::RevenueOS::Success::ExpansionConverter::InvalidStateError,
                    ::RevenueOS::Success::VoiceCallService::InvalidStateError,
                    ::RevenueOS::Ecosystem::AgencyLinkService::InvalidStateError,
                    ::RevenueOS::Ecosystem::ApiKeyService::InvalidStateError,
                    ::RevenueOS::Ecosystem::WebhookEndpointService::InvalidStateError,
                    ::RevenueOS::PlatformAdmin::SupportSessionService::InvalidStateError,
                    ::RevenueOS::Billing::InvoiceService::InvalidStateError,
                    ::RevenueOS::Billing::CheckoutService::InvalidStateError,
                    ::RevenueOS::Billing::CheckoutService::ProhibitedCardDataError,
                    ::RevenueOS::Billing::ProfitabilityGuard::ProfitabilityThrottleError,
                    ::RevenueOS::Finance::SpendingGuard::StaleApprovalError,
                    ::RevenueOS::Finance::SpendingGuard::InsufficientBudgetError,
                    ::RevenueOS::Finance::SpendingGuard::InvalidStateError,
                    ::RevenueOS::Finance::SpendingGuard::IdempotencyConflictError,
                    ::RevenueOS::Finance::Ledger::IdempotencyConflictError,
                    ActiveRecord::RecordInvalid,
                    ArgumentError,
                    ActionController::ParameterMissing do |e|
          render json: { error: 'unprocessable_entity', message: e.message }, status: 422
        end

        rescue_from ::RevenueOS::Billing::PaymentAdapter::ProviderNotActivatedError do |e|
          render json: { error: 'service_unavailable', message: e.message }, status: 503
        end

        private

        def authenticate_user!
          return if user_signed_in?

          response.headers['Cache-Control'] = 'no-store'
          render json: { error: 'unauthorized', message: 'Authentication required' }, status: 401
        end

        def enforce_json_format
          request.format = :json
        end

        def prevent_caching
          response.headers['Cache-Control'] = 'no-store'
        end

        def authenticate_api_user!
          return if user_signed_in? && current_user&.active_for_authentication?

          render json: { error: 'unauthorized', message: 'Authentication required' }, status: 401
        end

        def reset_revenue_os_current
          yield
        ensure
          ::RevenueOS::Current.reset
        end

        def resolve_account_context!
          ctx = ::RevenueOS::TenantContext.resolve(
            user: current_user,
            account_slug: params[:account_slug]
          )
          raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account access denied' unless ctx

          ::RevenueOS::Current.user = ctx.user
          ::RevenueOS::Current.account = ctx.account
          ctx
        end
      end
    end
  end
end
