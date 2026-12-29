module RevenueOS
  module Finance
    class SpendingGuard
      class AuthorizationError < StandardError; end
      class StaleApprovalError < StandardError; end
      class InsufficientBudgetError < StandardError; end
      class InvalidStateError < StandardError; end
      class IdempotencyConflictError < StandardError; end

      NO_SPEND_LEVELS = %w[F0 F1].freeze
      AUTONOMOUS_BUDGET_LEVELS = %w[F3 F4 F5].freeze

      def self.reserve!(budget:, amount_minor:, idempotency_key:, expected_approval_version:, explicit_human_approval: false, expires_at: nil)
        raise ArgumentError, 'budget must be a persisted BudgetAllocation' unless budget.is_a?(RevenueOS::Finance::BudgetAllocation) && budget.persisted?
        amount = amount_minor.to_i
        raise ArgumentError, 'amount_minor must be a positive integer' unless amount_minor.is_a?(Integer) && amount > 0
        key = idempotency_key.to_s.strip
        raise ArgumentError, 'idempotency_key is required' if key.empty?

        ActiveRecord::Base.transaction do
          locked_budget = RevenueOS::Finance::BudgetAllocation.lock('FOR UPDATE').find(budget.id)

          existing = RevenueOS::Finance::BudgetReservation.find_by(idempotency_key: key)
          if existing
            return verify_reservation_replay!(existing, budget: locked_budget, amount_minor: amount)
          end

          unless locked_budget.customer_account&.operational?
            raise AuthorizationError, 'Customer account is not operational'
          end

          unless locked_budget.status == 'active'
            raise InvalidStateError, "Budget allocation is #{locked_budget.status}"
          end

          unless expected_approval_version.to_i == locked_budget.approval_version
            raise StaleApprovalError, "Stale approval_version (expected #{locked_budget.approval_version}, got #{expected_approval_version})"
          end

          level = locked_budget.financial_autonomy_level
          if NO_SPEND_LEVELS.include?(level)
            raise AuthorizationError, "Financial autonomy #{level} prohibits spending reservations"
          elsif level == 'F2'
            unless explicit_human_approval == true
              raise AuthorizationError, 'Financial autonomy F2 requires explicit human approval'
            end
          elsif !AUTONOMOUS_BUDGET_LEVELS.include?(level)
            raise AuthorizationError, "Unsupported financial autonomy level: #{level}"
          end

          if amount > locked_budget.available_minor
            raise InsufficientBudgetError, "Requested #{amount} exceeds available #{locked_budget.available_minor}"
          end

          locked_budget.update!(reserved_minor: locked_budget.reserved_minor + amount)

          RevenueOS::Finance::BudgetReservation.create!(
            budget_allocation: locked_budget,
            customer_account: locked_budget.customer_account,
            amount_minor: amount,
            approval_version: locked_budget.approval_version,
            idempotency_key: key,
            status: 'reserved',
            expires_at: expires_at
          )
        end
      end

      def self.commit!(reservation:)
        raise ArgumentError, 'reservation must be a persisted BudgetReservation' unless reservation.is_a?(RevenueOS::Finance::BudgetReservation) && reservation.persisted?

        ActiveRecord::Base.transaction do
          # Canonical lock order: BudgetAllocation -> BudgetReservation
          locked_budget = RevenueOS::Finance::BudgetAllocation.lock('FOR UPDATE').find(reservation.budget_allocation_id)
          locked_res = RevenueOS::Finance::BudgetReservation.lock('FOR UPDATE').find(reservation.id)

          return locked_res if locked_res.status == 'committed'
          raise InvalidStateError, "Cannot commit reservation in status '#{locked_res.status}'" unless locked_res.status == 'reserved'

          if locked_budget.reserved_minor < locked_res.amount_minor
            raise InvalidStateError, 'Budget reserved_minor is less than reservation amount'
          end

          locked_budget.update!(
            reserved_minor: locked_budget.reserved_minor - locked_res.amount_minor,
            spent_minor: locked_budget.spent_minor + locked_res.amount_minor
          )
          locked_res.update!(status: 'committed')

          RevenueOS::Finance::Ledger.post!(
            account: locked_budget.customer_account,
            business: locked_budget.business,
            entry_type: 'credit_debit',
            amount_minor: -locked_res.amount_minor,
            currency: locked_budget.currency,
            idempotency_key: "reservation_commit:#{locked_res.idempotency_key}",
            reference: locked_res,
            metadata: {
              budget_allocation_id: locked_budget.id,
              approval_version: locked_res.approval_version
            }
          )

          locked_res
        end
      end

      def self.release!(reservation:)
        raise ArgumentError, 'reservation must be a persisted BudgetReservation' unless reservation.is_a?(RevenueOS::Finance::BudgetReservation) && reservation.persisted?

        ActiveRecord::Base.transaction do
          # Canonical lock order: BudgetAllocation -> BudgetReservation
          locked_budget = RevenueOS::Finance::BudgetAllocation.lock('FOR UPDATE').find(reservation.budget_allocation_id)
          locked_res = RevenueOS::Finance::BudgetReservation.lock('FOR UPDATE').find(reservation.id)

          return locked_res if locked_res.status == 'released'
          raise InvalidStateError, "Cannot release reservation in status '#{locked_res.status}'" unless locked_res.status == 'reserved'

          if locked_budget.reserved_minor < locked_res.amount_minor
            raise InvalidStateError, 'Budget reserved_minor is less than reservation amount'
          end

          locked_budget.update!(reserved_minor: locked_budget.reserved_minor - locked_res.amount_minor)
          locked_res.update!(status: 'released')
          locked_res
        end
      end

      private_class_method def self.verify_reservation_replay!(existing, budget:, amount_minor:)
        matches = existing.budget_allocation_id == budget.id &&
                  existing.customer_account_id == budget.customer_account_id &&
                  existing.amount_minor == amount_minor
        raise IdempotencyConflictError, "Reservation idempotency_key '#{existing.idempotency_key}' used with conflicting parameters" unless matches

        existing
      end
    end
  end
end
