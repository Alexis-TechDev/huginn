class CreateLeadIntelligence < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_leads do |t|
      t.references :user, null: false, index: true, foreign_key: true
      t.string :business, null: false
      t.string :source, null: false
      t.string :source_url, null: false, limit: 2048
      t.string :fingerprint, null: false
      t.string :author
      t.string :location
      t.string :title
      t.text :content, null: false
      t.string :intent
      t.integer :score, default: 0, null: false
      t.string :priority, default: 'irrelevant', null: false
      t.string :status, default: 'new', null: false
      t.text :response_draft
      t.text :ai_explanation
      t.datetime :next_follow_up_at
      t.datetime :notified_at
      t.datetime :source_published_at
      t.timestamps
    end
    add_index :lead_intelligence_leads, [:user_id, :fingerprint], unique: true, name: 'index_leads_owner_fingerprint'
    add_index :lead_intelligence_leads, [:user_id, :business, :priority]
    add_index :lead_intelligence_leads, [:user_id, :next_follow_up_at]
    create_table :lead_intelligence_sources do |t|
      t.references :user, null: false, foreign_key: true
      t.string :business, null: false
      t.string :name, null: false
      t.string :feed_url, null: false, limit: 2048
      t.boolean :enabled, default: true, null: false
      t.datetime :last_scanned_at
      t.timestamps
    end
  end
end
