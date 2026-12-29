class CreateRevenueOSConversionSuite < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_offerings do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :sku_code, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :unit_price_minor, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps

      t.index [:business_id, :sku_code], unique: true,
        name: 'index_revenue_os_offerings_on_biz_sku'
      t.check_constraint "category IN ('service', 'product', 'property', 'retainer', 'package')",
        name: 'revenue_os_offerings_category_check'
      t.check_constraint 'unit_price_minor >= 0',
        name: 'revenue_os_offerings_unit_price_check'
    end

    create_table :revenue_os_appointments do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :deal, null: true, foreign_key: { to_table: :revenue_os_deals }
      t.references :assigned_user, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.string :appointment_type, null: false
      t.datetime :scheduled_at, null: false
      t.integer :duration_minutes, null: false, default: 30
      t.string :location_or_link, null: true
      t.string :status, null: false, default: 'scheduled'
      t.timestamps

      t.index [:business_id, :status, :scheduled_at],
        name: 'index_revenue_os_appointments_on_biz_status_scheduled'
      t.check_constraint "appointment_type IN ('inspection', 'consultation', 'demo', 'follow_up')",
        name: 'revenue_os_appointments_type_check'
      t.check_constraint 'duration_minutes > 0 AND duration_minutes <= 480',
        name: 'revenue_os_appointments_duration_check'
      t.check_constraint "status IN ('scheduled', 'completed', 'cancelled', 'no_show')",
        name: 'revenue_os_appointments_status_check'
    end

    create_table :revenue_os_proposals do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :deal, null: false, foreign_key: { to_table: :revenue_os_deals }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.string :currency, null: false, default: 'NGN'
      t.bigint :total_minor, null: false, default: 0
      t.jsonb :line_items, null: false, default: []
      t.text :terms_summary, null: true
      t.string :status, null: false, default: 'draft'
      t.datetime :valid_until, null: true
      t.datetime :decided_at, null: true
      t.timestamps

      t.index [:business_id, :deal_id, :status],
        name: 'index_revenue_os_proposals_on_biz_deal_status'
      t.check_constraint 'total_minor >= 0',
        name: 'revenue_os_proposals_total_minor_check'
      t.check_constraint "status IN ('draft', 'ready', 'accepted', 'declined', 'expired')",
        name: 'revenue_os_proposals_status_check'
    end
  end
end
