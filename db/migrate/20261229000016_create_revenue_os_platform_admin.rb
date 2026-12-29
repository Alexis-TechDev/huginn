class CreateRevenueOSPlatformAdmin < ActiveRecord::Migration[8.1]
  def change
    create_table :platform_admin_roles do |t|
      t.references :user, null: false, foreign_key: { to_table: :users }
      t.string :role, null: false
      t.string :status, null: false, default: 'active'
      t.references :granted_by_user, null: true, foreign_key: { to_table: :users }
      t.references :revoked_by_user, null: true, foreign_key: { to_table: :users }
      t.datetime :revoked_at, null: true
      t.timestamps
    end

    add_index :platform_admin_roles, [:user_id, :role],
              unique: true, where: "status = 'active'",
              name: 'idx_platform_admin_roles_active_user_role'
    add_check_constraint :platform_admin_roles,
                         "role IN ('super_admin', 'support_admin', 'finance_admin', 'security_admin')",
                         name: 'chk_platform_admin_roles_role'
    add_check_constraint :platform_admin_roles,
                         "status IN ('active', 'revoked')",
                         name: 'chk_platform_admin_roles_status'

    create_table :platform_admin_mfa_credentials do |t|
      t.references :user, null: false, foreign_key: { to_table: :users }, index: { unique: true }
      t.text :encrypted_totp_secret, null: false
      t.jsonb :recovery_code_digests, null: false, default: []
      t.datetime :enabled_at, null: true
      t.bigint :last_used_timestep, null: true
      t.integer :failed_attempts, null: false, default: 0
      t.datetime :locked_until, null: true
      t.timestamps
    end

    add_check_constraint :platform_admin_mfa_credentials,
                         'failed_attempts >= 0',
                         name: 'chk_platform_admin_mfa_failed_non_neg'

    create_table :support_access_sessions do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :target_user, null: false, foreign_key: { to_table: :users }
      t.references :support_admin_user, null: false, foreign_key: { to_table: :users }
      t.references :approved_by_user, null: true, foreign_key: { to_table: :users }
      t.string :access_mode, null: false
      t.text :reason, null: false
      t.string :status, null: false, default: 'pending'
      t.datetime :expires_at, null: false
      t.datetime :activated_at, null: true
      t.references :revoked_by_user, null: true, foreign_key: { to_table: :users }
      t.datetime :revoked_at, null: true
      t.timestamps
    end

    add_index :support_access_sessions, [:customer_account_id, :status, :expires_at],
              name: 'idx_support_access_sessions_acct_status_exp'
    add_check_constraint :support_access_sessions,
                         "access_mode IN ('customer_consented', 'emergency_break_glass')",
                         name: 'chk_support_access_sessions_mode'
    add_check_constraint :support_access_sessions,
                         "status IN ('pending', 'active', 'expired', 'revoked')",
                         name: 'chk_support_access_sessions_status'
    add_check_constraint :support_access_sessions,
                         "access_mode <> 'emergency_break_glass' OR length(btrim(reason)) >= 20",
                         name: 'chk_support_access_sessions_break_glass_reason'

    create_table :platform_admin_audit_events do |t|
      t.references :actor_user, null: false, foreign_key: { to_table: :users }
      t.references :customer_account, null: true, foreign_key: { to_table: :customer_accounts }
      t.string :event_type, null: false
      t.string :target_type, null: true
      t.bigint :target_id, null: true
      t.jsonb :metadata, null: false, default: {}
      t.datetime :created_at, null: false
    end

    add_index :platform_admin_audit_events, [:event_type, :created_at],
              name: 'idx_platform_admin_audit_event_type_created'
    add_index :platform_admin_audit_events, [:customer_account_id, :created_at],
              name: 'idx_platform_admin_audit_acct_created'
  end
end
