class CreateInternalAlertDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :lead_intelligence_alert_deliveries do |t|
      t.references :lead, null: false, index: false, foreign_key: {to_table: :lead_intelligence_leads, on_delete: :cascade}
      t.string :channel, null: false
      t.string :state, null: false
      t.string :error_class
      t.timestamps
    end
    add_index :lead_intelligence_alert_deliveries, [:lead_id, :channel], unique: true
  end
end
