class CreateRevenueOSCustomerAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :customer_accounts do |t|
      t.string :slug, null: false
      t.string :name, null: false
      t.string :status, null: false, default: 'active'
      t.references :owner_user, null: false, foreign_key: { to_table: :users }
      t.timestamps

      t.index :slug, unique: true
      t.check_constraint "status IN ('active', 'trial', 'suspended', 'closed')",
        name: 'customer_accounts_status_check'
      t.check_constraint "slug ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$'",
        name: 'customer_accounts_slug_format_check'
    end

    create_table :account_memberships do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :role, null: false, default: 'member'
      t.string :status, null: false, default: 'active'
      t.timestamps

      t.index [:customer_account_id, :user_id], unique: true
      t.check_constraint "role IN ('owner', 'admin', 'member')",
        name: 'account_memberships_role_check'
      t.check_constraint "status IN ('active', 'invited', 'revoked')",
        name: 'account_memberships_status_check'
    end

    add_reference :lead_intelligence_businesses, :customer_account,
      null: true, foreign_key: true, index: true
  end
end
