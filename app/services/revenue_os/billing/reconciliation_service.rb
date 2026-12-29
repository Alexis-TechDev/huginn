module RevenueOS
  module Billing
    class ReconciliationService
      class AuthorizationError < StandardError; end

      def self.run!(actor:, account:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to run billing reconciliation'
        end

        paid_scope = RevenueOS::Billing::Invoice.where(customer_account_id: ctx.account.id, status: 'paid')
        paid_count = paid_scope.count
        paid_minor = paid_scope.sum(:total_minor).to_i

        ledger_credits_minor = RevenueOS::Finance::LedgerEntry
          .where(customer_account_id: ctx.account.id, entry_type: 'credit_grant')
          .where("idempotency_key LIKE 'billing-webhook:%'")
          .sum(:amount_minor)
          .to_i

        discrepancy = paid_minor - ledger_credits_minor
        status = discrepancy == 0 ? 'matched' : 'discrepancy_detected'

        ActiveRecord::Base.transaction do
          run = RevenueOS::Billing::ReconciliationRun.create!(
            customer_account: ctx.account,
            created_by_user: actor,
            status: status,
            invoices_paid_count: paid_count,
            invoices_paid_minor: paid_minor,
            ledger_payment_credits_minor: ledger_credits_minor,
            discrepancy_minor: discrepancy,
            details: {
              paid_invoice_ids: paid_scope.order(:id).pluck(:id)
            },
            created_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'billing.reconciliation_completed',
            actor: actor,
            account: ctx.account,
            target: run,
            metadata: {
              status: run.status,
              invoices_paid_count: paid_count,
              invoices_paid_minor: paid_minor,
              ledger_payment_credits_minor: ledger_credits_minor,
              discrepancy_minor: discrepancy
            },
            ip_address: ip_address
          )

          run
        end
      end
    end
  end
end
