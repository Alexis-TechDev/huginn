class CreateLeadIntelligenceBusinesses < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_businesses do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :lead_intelligence_businesses, :key, unique: true

    create_table :lead_intelligence_memberships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :role, null: false, default: 'member'
      t.timestamps
    end
    add_index :lead_intelligence_memberships, [:user_id, :business_id], unique: true, name: 'index_lead_memberships_on_user_and_business'
    add_index :lead_intelligence_memberships, [:business_id, :role]
  end
end
