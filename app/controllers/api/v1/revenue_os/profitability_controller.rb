module Api
  module V1
    module RevenueOS
      class ProfitabilityController < BaseController
        def show
          ctx = resolve_account_context!
          period_key = params[:period_key].presence || Time.current.utc.strftime('%Y-%m')
          min_margin_bps = params.key?(:min_margin_bps) ? Integer(params[:min_margin_bps]) : ::RevenueOS::Billing::ProfitabilityGuard::DEFAULT_MIN_MARGIN_BPS

          snapshot = ::RevenueOS::Billing::ProfitabilityGuard.evaluate!(
            account: ctx.account,
            period_key: period_key,
            min_margin_bps: min_margin_bps
          )

          render json: {
            profitability: {
              period_key: snapshot.period_key,
              currency: snapshot.currency,
              revenue_minor: snapshot.revenue_minor,
              cost_minor: snapshot.cost_minor,
              gross_profit_minor: snapshot.gross_profit_minor,
              margin_bps: snapshot.margin_bps,
              policy_status: snapshot.policy_status,
              updated_at: snapshot.updated_at&.iso8601
            }
          }, status: 200
        end

        def reconcile
          ctx = resolve_account_context!
          run = ::RevenueOS::Billing::ReconciliationService.run!(
            actor: current_user,
            account: ctx.account,
            ip_address: request.remote_ip
          )

          render json: {
            reconciliation_run: {
              id: run.id,
              status: run.status,
              invoices_paid_count: run.invoices_paid_count,
              invoices_paid_minor: run.invoices_paid_minor,
              ledger_payment_credits_minor: run.ledger_payment_credits_minor,
              discrepancy_minor: run.discrepancy_minor,
              created_at: run.created_at&.iso8601
            }
          }, status: 200
        end
      end
    end
  end
end
