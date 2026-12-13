class CreateLeadGeographicDecisions < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_geographic_decisions do |t|
      t.bigint :lead_id, null: false
      t.string :business, null: false
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.integer :policy_revision, null: false
      t.string :origin, null: false
      t.text :source_url, null: false
      t.jsonb :decision, null: false
      t.jsonb :evidence, null: false
      t.datetime :created_at, null: false
      t.index [:lead_id, :business, :id], name: 'lead_geographic_decision_history'
      t.check_constraint "policy_revision >= 0 AND origin IN ('discovery', 'analysis', 'reviewer')"
    end
    add_foreign_key :lead_intelligence_geographic_decisions, :lead_intelligence_leads,
      column: [:lead_id, :business], primary_key: [:id, :business], on_delete: :cascade
  end
end
