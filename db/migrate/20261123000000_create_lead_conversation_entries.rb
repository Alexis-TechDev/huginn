class CreateLeadConversationEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_conversation_entries do |t|
      t.references :lead, null: false, foreign_key: {to_table: :lead_intelligence_leads, on_delete: :cascade}
      t.string :channel, null: false
      t.string :reference, null: false
      t.string :kind, null: false
      t.text :body, null: false
      t.timestamps
      t.index [:lead_id, :channel, :reference], unique: true
    end
    add_column :lead_intelligence_leads, :outreach_state, :jsonb, null: false, default: {}
  end
end
