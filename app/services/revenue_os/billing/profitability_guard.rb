module RevenueOS
  module Billing
    class ProfitabilityGuard
      class ProfitabilityThrottleError < StandardError; end

      DEFAULT_MIN_MARGIN_BPS = 2000

      def self.evaluate!(account:, period_key:, min_margin_bps: DEFAULT_MIN_MARGIN_BPS, currency: 'NGN')
        raise ArgumentError, 'account must be a persisted CustomerAccount' unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?

        key = period_key.to_s.strip
        raise ArgumentError, 'period_key is required' if key.empty?

        range = parse_month_range(key)
        inv_scope = RevenueOS::Billing::Invoice.where(customer_account_id: account.id, status: 'paid', currency: currency.to_s)
        inv_scope = inv_scope.where(paid_at: range) if range

        debit_scope = RevenueOS::Finance::LedgerEntry.where(customer_account_id: account.id, entry_type: 'credit_debit', currency: currency.to_s)
        debit_scope = debit_scope.where(created_at: range) if range

        revenue_minor = inv_scope.sum(:total_minor).to_i
        cost_minor = debit_scope.sum(:amount_minor).to_i.abs
        gross_profit_minor = revenue_minor - cost_minor
        margin_bps = if revenue_minor > 0
                       ((gross_profit_minor * 10_000) / revenue_minor).to_i
                     elsif cost_minor > 0
                       -10_000
                     else
                       0
                     end

        policy_status = if gross_profit_minor < 0
                          'throttled'
                        elsif revenue_minor > 0 && margin_bps < min_margin_bps.to_i
                          'warning'
                        else
                          'healthy'
                        end

        snapshot = RevenueOS::Billing::ProfitabilitySnapshot.find_or_initialize_by(
          customer_account_id: account.id,
          period_key: key
        )
        snapshot.update!(
          currency: currency.to_s,
          revenue_minor: revenue_minor,
          cost_minor: cost_minor,
          gross_profit_minor: gross_profit_minor,
          margin_bps: margin_bps,
          policy_status: policy_status,
          details: { min_margin_bps: min_margin_bps.to_i }
        )
        snapshot
      end

      def self.ensure_spend_allowed!(account:, period_key:, proposed_cost_minor:, min_margin_bps: DEFAULT_MIN_MARGIN_BPS, currency: 'NGN')
        proposed = Integer(proposed_cost_minor)
        raise ArgumentError, 'proposed_cost_minor must be non-negative' if proposed < 0

        snapshot = evaluate!(account: account, period_key: period_key, min_margin_bps: min_margin_bps, currency: currency)
        return snapshot if proposed == 0

        projected_profit = snapshot.gross_profit_minor - proposed
        if projected_profit < 0
          raise ProfitabilityThrottleError,
                "Proposed spend (#{proposed}) would push account gross profit negative (#{projected_profit} #{snapshot.currency})"
        end

        snapshot
      end

      private_class_method def self.parse_month_range(period_key)
        return nil unless period_key.match?(/\A\d{4}-\d{2}\z/)

        start_date = Date.strptime(period_key, '%Y-%m')
        start_time = Time.utc(start_date.year, start_date.month, 1)
        end_time = start_time.next_month
        start_time...end_time
      rescue ArgumentError
        nil
      end
    end
  end
end
