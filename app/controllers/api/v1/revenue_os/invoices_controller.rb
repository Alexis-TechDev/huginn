module Api
  module V1
    module RevenueOS
      class InvoicesController < BaseController
        def index
          ctx = resolve_account_context!
          scope = ::RevenueOS::Billing::Invoice.where(customer_account_id: ctx.account.id)
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          invoices = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            invoices: invoices.map { |inv| serialize_invoice(inv) }
          }, status: 200
        end

        def create
          ctx = resolve_account_context!
          subscription = nil
          if params[:account_subscription_id].present?
            subscription = ::RevenueOS::AccountSubscription.find_by!(
              id: params[:account_subscription_id],
              customer_account_id: ctx.account.id
            )
          end

          invoice = ::RevenueOS::Billing::InvoiceService.create_draft!(
            actor: current_user,
            account: ctx.account,
            invoice_number: params.require(:invoice_number),
            line_items: params.require(:line_items),
            tax_minor: params.key?(:tax_minor) ? Integer(params[:tax_minor]) : 0,
            currency: params[:currency].presence || 'NGN',
            due_at: params[:due_at],
            subscription: subscription,
            ip_address: request.remote_ip
          )

          render json: { invoice: serialize_invoice(invoice) }, status: 201
        end

        def issue
          ctx = resolve_account_context!
          invoice = find_account_invoice!(ctx)
          issued = ::RevenueOS::Billing::InvoiceService.issue!(
            actor: current_user,
            account: ctx.account,
            invoice: invoice,
            ip_address: request.remote_ip
          )
          render json: { invoice: serialize_invoice(issued) }, status: 200
        end

        def void
          ctx = resolve_account_context!
          invoice = find_account_invoice!(ctx)
          voided = ::RevenueOS::Billing::InvoiceService.void!(
            actor: current_user,
            account: ctx.account,
            invoice: invoice,
            ip_address: request.remote_ip
          )
          render json: { invoice: serialize_invoice(voided) }, status: 200
        end

        def checkout
          ctx = resolve_account_context!
          invoice = find_account_invoice!(ctx)
          attempt = ::RevenueOS::Billing::CheckoutService.initiate_hosted_checkout!(
            actor: current_user,
            account: ctx.account,
            invoice: invoice,
            idempotency_key: params.require(:idempotency_key),
            provider: params[:provider].presence || 'mock_hosted',
            raw_params: params,
            ip_address: request.remote_ip
          )

          render json: { payment_attempt: serialize_attempt(attempt) }, status: 201
        end

        private

        def find_account_invoice!(ctx)
          ::RevenueOS::Billing::Invoice.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id
          )
        end

        def serialize_invoice(inv)
          {
            id: inv.id,
            invoice_number: inv.invoice_number,
            currency: inv.currency,
            subtotal_minor: inv.subtotal_minor,
            tax_minor: inv.tax_minor,
            total_minor: inv.total_minor,
            line_items: inv.line_items,
            status: inv.status,
            issued_at: inv.issued_at&.iso8601,
            due_at: inv.due_at&.iso8601,
            paid_at: inv.paid_at&.iso8601,
            voided_at: inv.voided_at&.iso8601,
            created_at: inv.created_at&.iso8601
          }
        end

        def serialize_attempt(att)
          {
            id: att.id,
            invoice_id: att.invoice_id,
            provider: att.provider,
            provider_reference: att.provider_reference,
            idempotency_key: att.idempotency_key,
            currency: att.currency,
            amount_minor: att.amount_minor,
            checkout_url: att.checkout_url,
            status: att.status,
            initiated_at: att.initiated_at&.iso8601,
            completed_at: att.completed_at&.iso8601
          }
        end
      end
    end
  end
end
