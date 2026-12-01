class CreateIntegrationInfrastructure < ActiveRecord::Migration[8.1]
  def change
    create_table :integration_connections do |t|
      t.string :business, null: false
      t.string :provider, null: false
      t.uuid :public_id, default: -> { 'gen_random_uuid()' }, null: false
      t.references :user_credential, null: false, index: {unique: true}, foreign_key: true
      t.boolean :enabled, default: false, null: false
      t.timestamps
      t.index :public_id, unique: true
      t.index [:id, :business], unique: true
    end
    add_foreign_key :integration_connections, :lead_intelligence_businesses, column: :business, primary_key: :key
    create_table :integration_capabilities do |t|
      t.references :connection_record, null: false, foreign_key: {to_table: :integration_connections}
      t.string :name, null: false
      t.string :health, default: 'unknown', null: false
      t.datetime :checked_at
      t.index [:connection_record_id, :name], unique: true
      t.check_constraint "health IN ('unknown','healthy','degraded')"
    end
    add_index :lead_intelligence_leads, [:id, :business], unique: true, name: 'int_lead_business_identity'
    create_table :integration_mappings do |t|
      t.bigint :connection_record_id, null: false
      t.string :business, null: false
      t.bigint :lead_id, null: false
      t.string :external_id, null: false
      t.timestamps
      t.index [:connection_record_id, :external_id], unique: true
      t.index [:connection_record_id, :lead_id], unique: true
    end
    add_foreign_key :integration_mappings, :integration_connections, column: [:connection_record_id, :business], primary_key: [:id, :business]
    add_foreign_key :integration_mappings, :lead_intelligence_leads, column: [:lead_id, :business], primary_key: [:id, :business]
    create_table :integration_events do |t|
      t.references :connection_record, null: false, foreign_key: {to_table: :integration_connections}
      t.string :external_id, null: false
      t.string :event_type, null: false
      t.string :person_id
      t.string :digest, null: false, limit: 64
      t.text :sealed_payload, null: false
      t.string :status, null: false, default: 'pending'
      t.string :reason
      t.integer :attempts, null: false, default: 0
      t.datetime :retry_at
      t.datetime :processed_at
      t.timestamps
      t.index [:connection_record_id, :external_id], unique: true
      t.index [:status, :retry_at]
      t.check_constraint "status IN ('pending','retry','processed','quarantined') AND attempts >= 0"
    end
    create_table :integration_audits do |t|
      t.references :connection_record, null: false, foreign_key: {to_table: :integration_connections}
      t.references :actor, foreign_key: {to_table: :users}
      t.string :action, null: false
      t.string :external_id
      t.datetime :created_at, null: false
    end
  end
end
