class CreateRevenueOSSubscriptionsAndFeatures < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_features do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.boolean :active, null: false, default: true
      t.timestamps

      t.index :key, unique: true
      t.check_constraint "key ~ '^[a-z][a-z0-9_]{1,63}$'",
        name: 'revenue_os_features_key_format_check'
    end

    create_table :subscription_plans do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.boolean :active, null: false, default: true
      t.timestamps

      t.index :code, unique: true
      t.check_constraint "code ~ '^[a-z0-9](?:[a-z0-9_-]{0,61}[a-z0-9])?$'",
        name: 'subscription_plans_code_format_check'
    end

    create_table :plan_versions do |t|
      t.references :subscription_plan, null: false, foreign_key: true
      t.integer :version_number, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :monthly_price_minor, null: false, default: 0
      t.bigint :annual_price_minor, null: true
      t.integer :business_limit, null: true
      t.integer :human_limit, null: true
      t.integer :ai_credits_monthly, null: true
      t.integer :discovery_monthly, null: true
      t.integer :storage_mb, null: true
      t.jsonb :feature_keys, null: false, default: []
      t.boolean :published, null: false, default: false
      t.timestamps

      t.index [:subscription_plan_id, :version_number], unique: true
      t.check_constraint 'version_number > 0', name: 'plan_versions_version_number_check'
      t.check_constraint 'monthly_price_minor >= 0', name: 'plan_versions_monthly_price_check'
      t.check_constraint 'annual_price_minor IS NULL OR annual_price_minor >= 0', name: 'plan_versions_annual_price_check'
      t.check_constraint 'business_limit IS NULL OR business_limit > 0', name: 'plan_versions_business_limit_check'
      t.check_constraint 'human_limit IS NULL OR human_limit > 0', name: 'plan_versions_human_limit_check'
      t.check_constraint 'ai_credits_monthly IS NULL OR ai_credits_monthly >= 0', name: 'plan_versions_ai_credits_check'
      t.check_constraint 'discovery_monthly IS NULL OR discovery_monthly >= 0', name: 'plan_versions_discovery_check'
      t.check_constraint 'storage_mb IS NULL OR storage_mb > 0', name: 'plan_versions_storage_mb_check'
    end

    create_table :account_subscriptions do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :plan_version, null: false, foreign_key: true
      t.string :status, null: false, default: 'trial'
      t.string :billing_cycle, null: false, default: 'monthly'
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: true
      t.datetime :grace_ends_at, null: true
      t.timestamps

      t.index [:customer_account_id, :status],
        name: 'index_account_subscriptions_on_account_and_status'
      t.check_constraint "status IN ('trial', 'pending', 'active', 'grace', 'expired', 'suspended')",
        name: 'account_subscriptions_status_check'
      t.check_constraint "billing_cycle IN ('trial', 'monthly', 'annual', 'custom')",
        name: 'account_subscriptions_billing_cycle_check'
    end
  end
end
