class CreateRevenueOSAiWorkforce < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_worker_roles do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :department, null: false
      t.string :min_autonomy_level, null: false, default: 'A1'
      t.boolean :active, null: false, default: true
      t.timestamps

      t.index :key, unique: true
      t.check_constraint "key ~ '^[a-z][a-z0-9_]{1,63}$'",
        name: 'ai_worker_roles_key_format_check'
      t.check_constraint "min_autonomy_level IN ('A1', 'A2', 'A3', 'A4', 'A5')",
        name: 'ai_worker_roles_min_autonomy_check'
    end

    create_table :ai_task_runs do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :ai_worker_role, null: false, foreign_key: true
      t.references :requested_by_user, null: false, foreign_key: { to_table: :users }
      t.references :approved_by_user, null: true, foreign_key: { to_table: :users }
      t.string :task_type, null: false
      t.string :status, null: false, default: 'awaiting_approval'
      t.string :autonomy_level_snapshot, null: false
      t.jsonb :input_payload, null: false, default: {}
      t.jsonb :brain_context_snapshot, null: false, default: {}
      t.jsonb :draft_output, null: false, default: {}
      t.datetime :reviewed_at, null: true
      t.timestamps

      t.index [:business_id, :status, :created_at],
        name: 'index_ai_task_runs_on_business_status_created_at'
      t.check_constraint "status IN ('awaiting_approval', 'approved', 'rejected', 'failed')",
        name: 'ai_task_runs_status_check'
      t.check_constraint "autonomy_level_snapshot IN ('A0', 'A1', 'A2', 'A3', 'A4', 'A5')",
        name: 'ai_task_runs_autonomy_snapshot_check'
    end
  end
end
