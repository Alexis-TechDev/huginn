class CreateGeographicPolicies < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_geographic_policies do |t|
      t.references :business, null: false, index: { unique: true },
        foreign_key: { to_table: :lead_intelligence_businesses }
      t.integer :revision, null: false
      t.jsonb :settings, null: false
      t.timestamps
      t.check_constraint 'revision > 0'
    end

    create_table :lead_intelligence_geographic_policy_events do |t|
      t.references :policy, null: false, index: false, foreign_key: { to_table: :lead_intelligence_geographic_policies }
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.integer :revision, null: false
      t.jsonb :settings, null: false
      t.datetime :created_at, null: false
      t.index [:policy_id, :revision], unique: true
    end
  end
end
