module RevenueOS
  module Finance
    class Ledger
      class IdempotencyConflictError < StandardError; end

      def self.post!(account:, entry_type:, amount_minor:, idempotency_key:, currency: 'NGN', business: nil, reference: nil, metadata: {})
        raise ArgumentError, 'account must be a persisted CustomerAccount' unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?
        key = idempotency_key.to_s.strip
        raise ArgumentError, 'idempotency_key is required' if key.empty?

        existing = RevenueOS::Finance::LedgerEntry.find_by(idempotency_key: key)
        if existing
          return verify_replay!(existing, account: account, entry_type: entry_type, amount_minor: amount_minor, currency: currency)
        end

        RevenueOS::Finance::LedgerEntry.create!(
          customer_account: account,
          business: business,
          entry_type: entry_type.to_s,
          amount_minor: amount_minor.to_i,
          currency: currency.to_s,
          idempotency_key: key,
          reference_type: reference&.class&.name,
          reference_id: reference&.id,
          metadata: metadata.is_a?(Hash) ? metadata : {},
          created_at: Time.current
        )
      rescue ActiveRecord::RecordNotUnique
        existing = RevenueOS::Finance::LedgerEntry.find_by!(idempotency_key: key)
        verify_replay!(existing, account: account, entry_type: entry_type, amount_minor: amount_minor, currency: currency)
      end

      def self.balance_minor(account:, currency: 'NGN')
        raise ArgumentError, 'account must be a persisted CustomerAccount' unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?

        RevenueOS::Finance::LedgerEntry
          .where(customer_account_id: account.id, currency: currency.to_s)
          .sum(:amount_minor)
          .to_i
      end

      private_class_method def self.verify_replay!(existing, account:, entry_type:, amount_minor:, currency:)
        matches = existing.customer_account_id == account.id &&
                  existing.entry_type == entry_type.to_s &&
                  existing.amount_minor == amount_minor.to_i &&
                  existing.currency == currency.to_s
        raise IdempotencyConflictError, "Idempotency key '#{existing.idempotency_key}' already used with conflicting attributes" unless matches

        existing
      end
    end
  end
end
