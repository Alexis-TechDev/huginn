class CreateRevenueOSCustomerSuccess < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_renewals do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :deal, null: false, foreign_key: { to_table: :revenue_os_deals }
      t.references :owner_user, null: false, foreign_key: { to_table: :users }
      t.string :currency, null: false, default: 'NGN'
      t.bigint :contract_value_minor, null: false
      t.integer :health_score, null: false, default: 75
      t.date :renewal_date, null: false
      t.string :status, null: false, default: 'active'
      t.datetime :decided_at, null: true
      t.timestamps
    end

    add_index :revenue_os_renewals, [:business_id, :status, :renewal_date],
              name: 'idx_ros_renewals_biz_status_date'
    add_check_constraint :revenue_os_renewals,
                         'contract_value_minor >= 0',
                         name: 'chk_ros_renewals_value_non_neg'
    add_check_constraint :revenue_os_renewals,
                         'health_score >= 0 AND health_score <= 100',
                         name: 'chk_ros_renewals_health_range'
    add_check_constraint :revenue_os_renewals,
                         "status IN ('active', 'at_risk', 'renewed', 'churned')",
                         name: 'chk_ros_renewals_status'

    create_table :revenue_os_expansion_signals do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :renewal, null: true, foreign_key: { to_table: :revenue_os_renewals }
      t.references :opportunity, null: true, foreign_key: { to_table: :revenue_os_opportunities }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :signal_type, null: false
      t.string :title, null: false
      t.string :prospect_name, null: true
      t.string :prospect_company, null: true
      t.string :location_text, null: true
      t.text :signal_text, null: false
      t.bigint :estimated_value_minor, null: false, default: 0
      t.string :status, null: false, default: 'open'
      t.timestamps
    end

    add_index :revenue_os_expansion_signals, [:business_id, :signal_type, :status],
              name: 'idx_ros_expansion_signals_biz_type_status'
    add_check_constraint :revenue_os_expansion_signals,
                         "signal_type IN ('upsell', 'referral', 'cross_sell')",
                         name: 'chk_ros_expansion_signals_type'
    add_check_constraint :revenue_os_expansion_signals,
                         'estimated_value_minor >= 0',
                         name: 'chk_ros_expansion_signals_value_non_neg'
    add_check_constraint :revenue_os_expansion_signals,
                         "status IN ('open', 'converted', 'dismissed')",
                         name: 'chk_ros_expansion_signals_status'

    create_table :revenue_os_voice_call_logs do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :deal, null: true, foreign_key: { to_table: :revenue_os_deals }
      t.references :renewal, null: true, foreign_key: { to_table: :revenue_os_renewals }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :direction, null: false
      t.boolean :consent_recorded, null: false, default: false
      t.string :autonomy_level_snapshot, null: false
      t.integer :duration_seconds, null: false, default: 0
      t.string :disposition, null: false
      t.text :transcript_summary, null: false
      t.jsonb :brain_context_snapshot, null: false, default: {}
      t.datetime :created_at, null: false
    end

    add_index :revenue_os_voice_call_logs, [:business_id, :direction, :created_at],
              name: 'idx_ros_voice_calls_biz_dir_created'
    add_check_constraint :revenue_os_voice_call_logs,
                         "direction IN ('inbound', 'outbound_authorized')",
                         name: 'chk_ros_voice_calls_direction'
    add_check_constraint :revenue_os_voice_call_logs,
                         "autonomy_level_snapshot IN ('A0', 'A1', 'A2', 'A3', 'A4', 'A5')",
                         name: 'chk_ros_voice_calls_autonomy'
    add_check_constraint :revenue_os_voice_call_logs,
                         'duration_seconds >= 0 AND duration_seconds <= 7200',
                         name: 'chk_ros_voice_calls_duration'
    add_check_constraint :revenue_os_voice_call_logs,
                         "disposition IN ('completed', 'follow_up_needed', 'escalated_human', 'declined', 'no_answer')",
                         name: 'chk_ros_voice_calls_disposition'
    add_check_constraint :revenue_os_voice_call_logs,
                         "direction <> 'outbound_authorized' OR consent_recorded = true",
                         name: 'chk_ros_voice_calls_outbound_consent'
  end
end
