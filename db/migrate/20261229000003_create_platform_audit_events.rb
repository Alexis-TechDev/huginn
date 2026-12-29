class CreatePlatformAuditEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :platform_audit_events do |t|
      t.references :customer_account, null: true, foreign_key: { on_delete: :nullify }
      t.references :business, null: true, foreign_key: { to_table: :lead_intelligence_businesses, on_delete: :nullify }
      t.references :actor_user, null: true, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :action, null: false
      t.string :target_type, null: true
      t.bigint :target_id, null: true
      t.jsonb :metadata, null: false, default: {}
      t.string :ip_address, null: true
      t.datetime :created_at, null: false

      t.index [:customer_account_id, :created_at],
        name: 'index_platform_audit_events_on_account_and_created_at'
      t.index [:action, :created_at],
        name: 'index_platform_audit_events_on_action_and_created_at'
      t.index [:target_type, :target_id],
        name: 'index_platform_audit_events_on_target'
    end
  end
end
