class AddFollowUpDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_reminders do |t|
      t.references :lead, null: false, foreign_key: {to_table: :lead_intelligence_leads, on_delete: :cascade}
      t.datetime :due_at, null: false
      t.string :channel, null: false
      t.string :state, null: false
      t.string :error_class
      t.timestamps
    end
    add_index :lead_intelligence_reminders, [:lead_id, :due_at, :channel], unique: true, name: 'unique_follow_up_delivery'
  end
end
