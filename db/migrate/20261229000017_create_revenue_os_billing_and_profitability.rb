class CreateRevenueOSBillingAndProfitability < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_invoices do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :account_subscription, null: true, foreign_key: { to_table: :account_subscriptions }
      t.references :created_by_user, null: true, foreign_key: { to_table: :users }
      t.string :invoice_number, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :subtotal_minor, null: false
      t.bigint :tax_minor, null: false, default: 0
      t.bigint :total_minor, null: false
      t.jsonb :line_items, null: false, default: []
      t.string :status, null: false, default: 'draft'
      t.datetime :issued_at, null: true
      t.datetime :due_at, null: true
      t.datetime :paid_at, null: true
      t.datetime :voided_at, null: true
      t.timestamps
    end

    add_index :revenue_os_invoices, [:customer_account_id, :invoice_number],
              unique: true, name: 'idx_ros_invoices_acct_number'
    add_index :revenue_os_invoices, [:customer_account_id, :status, :created_at],
              name: 'idx_ros_invoices_acct_status_created'
    add_check_constraint :revenue_os_invoices, 'subtotal_minor >= 0', name: 'chk_ros_invoices_subtotal_non_neg'
    add_check_constraint :revenue_os_invoices, 'tax_minor >= 0', name: 'chk_ros_invoices_tax_non_neg'
    add_check_constraint :revenue_os_invoices,
                         'total_minor >= 0 AND total_minor = subtotal_minor + tax_minor',
                         name: 'chk_ros_invoices_total_sum'
    add_check_constraint :revenue_os_invoices,
                         "status IN ('draft', 'issued', 'paid', 'void', 'refunded')",
                         name: 'chk_ros_invoices_status'

    create_table :revenue_os_payment_attempts do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :invoice, null: false, foreign_key: { to_table: :revenue_os_invoices }
      t.string :provider, null: false
      t.string :provider_reference, null: false
      t.string :idempotency_key, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :amount_minor, null: false
      t.string :checkout_url, null: true
      t.string :status, null: false, default: 'pending'
      t.jsonb :metadata, null: false, default: {}
      t.datetime :initiated_at, null: false
      t.datetime :completed_at, null: true
      t.timestamps
    end

    add_index :revenue_os_payment_attempts, :provider_reference, unique: true, name: 'idx_ros_payment_attempts_provider_ref'
    add_index :revenue_os_payment_attempts, :idempotency_key, unique: true, name: 'idx_ros_payment_attempts_idempotency'
    add_index :revenue_os_payment_attempts, [:invoice_id, :status], name: 'idx_ros_payment_attempts_inv_status'
    add_check_constraint :revenue_os_payment_attempts,
                         "provider IN ('mock_hosted', 'paystack', 'flutterwave')",
                         name: 'chk_ros_payment_attempts_provider'
    add_check_constraint :revenue_os_payment_attempts, 'amount_minor > 0', name: 'chk_ros_payment_attempts_amount_pos'
    add_check_constraint :revenue_os_payment_attempts,
                         "status IN ('pending', 'succeeded', 'failed', 'cancelled')",
                         name: 'chk_ros_payment_attempts_status'

    create_table :revenue_os_payment_webhook_events do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :invoice, null: false, foreign_key: { to_table: :revenue_os_invoices }
      t.references :payment_attempt, null: false, foreign_key: { to_table: :revenue_os_payment_attempts }
      t.string :provider, null: false
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.string :payload_sha256, null: false
      t.boolean :signature_verified, null: false
      t.string :outcome, null: false
      t.jsonb :sanitized_payload, null: false, default: {}
      t.datetime :created_at, null: false
    end

    add_index :revenue_os_payment_webhook_events, [:provider, :event_id],
              unique: true, name: 'idx_ros_payment_webhooks_provider_event'
    add_index :revenue_os_payment_webhook_events, [:customer_account_id, :created_at],
              name: 'idx_ros_payment_webhooks_acct_created'
    add_check_constraint :revenue_os_payment_webhook_events,
                         "provider IN ('mock_hosted', 'paystack', 'flutterwave')",
                         name: 'chk_ros_payment_webhooks_provider'
    add_check_constraint :revenue_os_payment_webhook_events,
                         'signature_verified = true',
                         name: 'chk_ros_payment_webhooks_sig_verified'
    add_check_constraint :revenue_os_payment_webhook_events,
                         "outcome IN ('reconciled', 'failed_payment', 'ignored_state')",
                         name: 'chk_ros_payment_webhooks_outcome'

    create_table :revenue_os_reconciliation_runs do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :created_by_user, null: true, foreign_key: { to_table: :users }
      t.string :status, null: false
      t.integer :invoices_paid_count, null: false, default: 0
      t.bigint :invoices_paid_minor, null: false, default: 0
      t.bigint :ledger_payment_credits_minor, null: false, default: 0
      t.bigint :discrepancy_minor, null: false, default: 0
      t.jsonb :details, null: false, default: {}
      t.datetime :created_at, null: false
    end

    add_index :revenue_os_reconciliation_runs, [:customer_account_id, :created_at],
              name: 'idx_ros_reconciliation_runs_acct_created'
    add_check_constraint :revenue_os_reconciliation_runs,
                         "status IN ('matched', 'discrepancy_detected')",
                         name: 'chk_ros_reconciliation_runs_status'
    add_check_constraint :revenue_os_reconciliation_runs, 'invoices_paid_count >= 0', name: 'chk_ros_reconciliation_runs_count_non_neg'
    add_check_constraint :revenue_os_reconciliation_runs, 'invoices_paid_minor >= 0', name: 'chk_ros_reconciliation_runs_inv_non_neg'
    add_check_constraint :revenue_os_reconciliation_runs, 'ledger_payment_credits_minor >= 0', name: 'chk_ros_reconciliation_runs_cred_non_neg'

    create_table :revenue_os_profitability_snapshots do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.string :period_key, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :revenue_minor, null: false, default: 0
      t.bigint :cost_minor, null: false, default: 0
      t.bigint :gross_profit_minor, null: false, default: 0
      t.integer :margin_bps, null: false, default: 0
      t.string :policy_status, null: false
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end

    add_index :revenue_os_profitability_snapshots, [:customer_account_id, :period_key],
              unique: true, name: 'idx_ros_profitability_acct_period'
    add_check_constraint :revenue_os_profitability_snapshots, 'revenue_minor >= 0', name: 'chk_ros_profitability_rev_non_neg'
    add_check_constraint :revenue_os_profitability_snapshots, 'cost_minor >= 0', name: 'chk_ros_profitability_cost_non_neg'
    add_check_constraint :revenue_os_profitability_snapshots,
                         "policy_status IN ('healthy', 'warning', 'throttled')",
                         name: 'chk_ros_profitability_policy_status'
  end
end
