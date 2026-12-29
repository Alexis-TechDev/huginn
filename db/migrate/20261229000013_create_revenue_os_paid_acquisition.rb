class CreateRevenueOSPaidAcquisition < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_ad_accounts do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :platform, null: false
      t.string :external_account_id, null: false
      t.string :account_name, null: false
      t.string :currency, null: false, default: 'NGN'
      t.string :status, null: false, default: 'connected'
      t.timestamps
    end

    add_index :revenue_os_ad_accounts, [:business_id, :platform, :external_account_id],
              unique: true, name: 'idx_ros_ad_accounts_biz_platform_ext'
    add_check_constraint :revenue_os_ad_accounts,
                         "platform IN ('meta', 'google', 'tiktok', 'linkedin')",
                         name: 'chk_ros_ad_accounts_platform'
    add_check_constraint :revenue_os_ad_accounts,
                         "status IN ('disconnected', 'connected', 'paused', 'revoked')",
                         name: 'chk_ros_ad_accounts_status'

    create_table :revenue_os_ad_campaigns do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :ad_account, null: false, foreign_key: { to_table: :revenue_os_ad_accounts }
      t.references :budget_allocation, null: false, foreign_key: { to_table: :budget_allocations }
      t.references :budget_reservation, null: true, foreign_key: { to_table: :budget_reservations }
      t.references :marketing_campaign, null: true, foreign_key: { to_table: :revenue_os_campaigns }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.string :objective, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :total_budget_minor, null: false
      t.bigint :daily_cap_minor, null: false
      t.bigint :spent_minor, null: false, default: 0
      t.string :status, null: false, default: 'draft'
      t.datetime :launched_at, null: true
      t.datetime :completed_at, null: true
      t.timestamps
    end

    add_index :revenue_os_ad_campaigns, [:business_id, :status, :created_at],
              name: 'idx_ros_ad_campaigns_biz_status_created'
    add_check_constraint :revenue_os_ad_campaigns,
                         "objective IN ('leads', 'traffic', 'conversions', 'awareness')",
                         name: 'chk_ros_ad_campaigns_objective'
    add_check_constraint :revenue_os_ad_campaigns,
                         'total_budget_minor > 0',
                         name: 'chk_ros_ad_campaigns_total_budget_pos'
    add_check_constraint :revenue_os_ad_campaigns,
                         'daily_cap_minor > 0',
                         name: 'chk_ros_ad_campaigns_daily_cap_pos'
    add_check_constraint :revenue_os_ad_campaigns,
                         'daily_cap_minor <= total_budget_minor',
                         name: 'chk_ros_ad_campaigns_daily_lte_total'
    add_check_constraint :revenue_os_ad_campaigns,
                         'spent_minor >= 0',
                         name: 'chk_ros_ad_campaigns_spent_non_neg'
    add_check_constraint :revenue_os_ad_campaigns,
                         "status IN ('draft', 'active', 'paused', 'completed')",
                         name: 'chk_ros_ad_campaigns_status'
  end
end
