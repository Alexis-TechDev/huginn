class CreateRevenueOSBusinessBrain < ActiveRecord::Migration[8.1]
  def change
    create_table :business_brains do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses },
                   index: { unique: true }
      t.string :industry, null: true
      t.text :summary, null: true
      t.text :target_market, null: true
      t.text :value_proposition, null: true
      t.text :brand_voice, null: true
      t.jsonb :prohibited_claims, null: false, default: []
      t.string :ai_autonomy_level, null: false, default: 'A1'
      t.references :updated_by_user, null: true, foreign_key: { to_table: :users }
      t.timestamps

      t.check_constraint "ai_autonomy_level IN ('A0', 'A1', 'A2', 'A3', 'A4', 'A5')",
        name: 'business_brains_ai_autonomy_check'
    end

    create_table :business_brain_entries do |t|
      t.references :business_brain, null: false, foreign_key: true
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :category, null: false
      t.string :title, null: false
      t.text :content, null: false
      t.string :status, null: false, default: 'draft'
      t.integer :version, null: false, default: 1
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.references :approved_by_user, null: true, foreign_key: { to_table: :users }
      t.datetime :approved_at, null: true
      t.timestamps

      t.index [:business_brain_id, :status, :category],
        name: 'index_business_brain_entries_on_brain_status_category'
      t.check_constraint(
        "category IN ('offer', 'pricing_rule', 'faq', 'policy', 'icp', 'objection', 'competitor', 'brand_guideline', 'case_study')",
        name: 'business_brain_entries_category_check'
      )
      t.check_constraint "status IN ('draft', 'approved', 'archived')",
        name: 'business_brain_entries_status_check'
      t.check_constraint 'version >= 1',
        name: 'business_brain_entries_version_check'
    end
  end
end
