class CreateWorkspaceInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :workspace_invitations do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: true, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :invited_by_user, null: false, foreign_key: { to_table: :users }
      t.string :email, null: false
      t.string :account_role, null: false, default: 'member'
      t.string :workspace_role, null: true
      t.string :token_digest, null: false
      t.string :status, null: false, default: 'pending'
      t.datetime :expires_at, null: false
      t.datetime :accepted_at, null: true
      t.references :accepted_by_user, null: true, foreign_key: { to_table: :users }
      t.timestamps

      t.index :token_digest, unique: true
      t.index [:customer_account_id, :email, :status],
        name: 'index_workspace_invitations_on_account_email_status'
      t.check_constraint "account_role IN ('admin', 'member')",
        name: 'workspace_invitations_account_role_check'
      t.check_constraint "workspace_role IS NULL OR workspace_role IN ('owner', 'admin', 'member')",
        name: 'workspace_invitations_workspace_role_check'
      t.check_constraint "status IN ('pending', 'accepted', 'revoked', 'expired')",
        name: 'workspace_invitations_status_check'
    end
  end
end
