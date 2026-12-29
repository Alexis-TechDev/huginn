class CreateRevenueOSFinancialCore < ActiveRecord::Migration[8.1]
  def change
    create_table :financial_ledger_entries do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: true, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :entry_type, null: false
      t.bigint :amount_minor, null: false
      t.string :currency, null: false, default: 'NGN'
      t.string :idempotency_key, null: false
      t.string :reference_type, null: true
      t.bigint :reference_id, null: true
      t.jsonb :metadata, null: false, default: {}
      t.datetime :created_at, null: false

      t.index :idempotency_key, unique: true
      t.index [:customer_account_id, :created_at],
        name: 'index_financial_ledger_entries_on_account_and_created_at'
      t.index [:customer_account_id, :currency],
        name: 'index_financial_ledger_entries_on_account_and_currency'
      t.check_constraint "entry_type IN ('credit_grant', 'credit_debit', 'credit_refund', 'credit_expiry', 'adjustment')",
        name: 'financial_ledger_entries_entry_type_check'
      t.check_constraint 'amount_minor <> 0',
        name: 'financial_ledger_entries_amount_nonzero_check'
      t.check_constraint(
        "(entry_type IN ('credit_grant', 'credit_refund') AND amount_minor > 0) OR " \
        "(entry_type IN ('credit_debit', 'credit_expiry') AND amount_minor < 0) OR " \
        "(entry_type = 'adjustment' AND amount_minor <> 0)",
        name: 'financial_ledger_entries_sign_direction_check'
      )
    end

    create_table :budget_allocations do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: true, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :name, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :limit_minor, null: false
      t.bigint :reserved_minor, null: false, default: 0
      t.bigint :spent_minor, null: false, default: 0
      t.string :financial_autonomy_level, null: false, default: 'F2'
      t.integer :approval_version, null: false, default: 1
      t.string :status, null: false, default: 'active'
      t.timestamps

      t.check_constraint 'limit_minor >= 0', name: 'budget_allocations_limit_check'
      t.check_constraint 'reserved_minor >= 0', name: 'budget_allocations_reserved_check'
      t.check_constraint 'spent_minor >= 0', name: 'budget_allocations_spent_check'
      t.check_constraint 'reserved_minor + spent_minor <= limit_minor', name: 'budget_allocations_ceiling_check'
      t.check_constraint "financial_autonomy_level IN ('F0', 'F1', 'F2', 'F3', 'F4', 'F5')",
        name: 'budget_allocations_autonomy_check'
      t.check_constraint 'approval_version >= 1', name: 'budget_allocations_approval_version_check'
      t.check_constraint "status IN ('active', 'paused', 'exhausted', 'closed')",
        name: 'budget_allocations_status_check'
    end

    create_table :budget_reservations do |t|
      t.references :budget_allocation, null: false, foreign_key: true
      t.references :customer_account, null: false, foreign_key: true
      t.bigint :amount_minor, null: false
      t.integer :approval_version, null: false
      t.string :idempotency_key, null: false
      t.string :status, null: false, default: 'reserved'
      t.datetime :expires_at, null: true
      t.timestamps

      t.index :idempotency_key, unique: true
      t.check_constraint 'amount_minor > 0', name: 'budget_reservations_amount_check'
      t.check_constraint 'approval_version >= 1', name: 'budget_reservations_approval_version_check'
      t.check_constraint "status IN ('reserved', 'committed', 'released', 'expired')",
        name: 'budget_reservations_status_check'
    end
  end
end
