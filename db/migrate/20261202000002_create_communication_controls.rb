class CreateCommunicationControls < ActiveRecord::Migration[8.1]
  def change
    create_table :communication_stops do |t|
      t.string :name, null: false, index: {unique: true}
      t.boolean :stopped, null: false, default: true
    end
    execute "INSERT INTO communication_stops (name, stopped) VALUES ('global', true)"
    create_table :communication_policies do |t|
      t.string :business, null: false, index: {unique: true}
      t.string :autonomy, null: false, default: 'manual'
      t.boolean :enabled, null: false, default: false
      t.boolean :stopped, null: false, default: true
      t.jsonb :channels, null: false, default: ['email']
      t.timestamps
      t.check_constraint "autonomy IN ('manual','semi_autonomous','bounded_autonomous') AND (NOT enabled OR autonomy = 'manual')"
    end
    add_foreign_key :communication_policies, :lead_intelligence_businesses, column: :business, primary_key: :key
    create_table :communication_intents do |t|
      t.string :business, null: false
      t.bigint :lead_id, null: false
      t.references :owner, null: false, foreign_key: {to_table: :users}
      t.references :creator, null: false, foreign_key: {to_table: :users}
      t.references :approver, foreign_key: {to_table: :users}
      t.string :operation_key, null: false
      t.integer :revision, null: false, default: 1
      t.string :digest, null: false
      t.string :approval_digest
      t.text :sealed_envelope, null: false
      t.string :status, null: false, default: 'draft'
      t.datetime :approved_at
      t.timestamps
      t.index [:business, :operation_key], unique: true
      t.check_constraint "revision > 0 AND status IN ('draft','queued','canceled','succeeded','uncertain')"
    end
    add_foreign_key :communication_intents, :lead_intelligence_leads, column: [:lead_id, :business], primary_key: [:id, :business]
    create_table :communication_outbox do |t|
      t.references :intent, null: false, foreign_key: {to_table: :communication_intents}
      t.integer :revision, null: false
      t.string :status, null: false, default: 'pending'
      t.string :receipt
      t.string :reason
      t.integer :attempts, null: false, default: 0
      t.timestamps
      t.index [:intent_id, :revision], unique: true
      t.index :status
      t.check_constraint "attempts BETWEEN 0 AND 1 AND status IN ('pending','claimed','succeeded','uncertain','canceled')"
    end
    create_table :communication_audits do |t|
      t.references :intent, foreign_key: {to_table: :communication_intents}
      t.references :actor, foreign_key: {to_table: :users}
      t.string :business
      t.string :action, null: false
      t.string :reason
      t.datetime :created_at, null: false
    end
  end
end
