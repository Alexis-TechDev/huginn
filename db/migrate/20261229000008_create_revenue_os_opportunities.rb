class CreateRevenueOSOpportunities < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_opportunities do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :created_by_user, null: true, foreign_key: { to_table: :users }
      t.string :source_channel, null: false
      t.string :title, null: false
      t.string :prospect_name, null: true
      t.string :prospect_company, null: true
      t.string :location_text, null: true
      t.text :signal_text, null: false
      t.integer :score_total, null: false, default: 0
      t.jsonb :score_breakdown, null: false, default: {}
      t.string :status, null: false, default: 'new'
      t.references :reviewed_by_user, null: true, foreign_key: { to_table: :users }
      t.datetime :reviewed_at, null: true
      t.timestamps

      t.index [:business_id, :status, :score_total],
        name: 'index_revenue_os_opportunities_on_biz_status_score'
      t.check_constraint(
        "source_channel IN ('manual', 'inbound_form', 'referral', 'social_signal', 'directory', 'partner')",
        name: 'revenue_os_opportunities_source_channel_check'
      )
      t.check_constraint 'score_total >= 0 AND score_total <= 95',
        name: 'revenue_os_opportunities_score_total_check'
      t.check_constraint "status IN ('new', 'qualified', 'disqualified', 'converted')",
        name: 'revenue_os_opportunities_status_check'
    end
  end
end
