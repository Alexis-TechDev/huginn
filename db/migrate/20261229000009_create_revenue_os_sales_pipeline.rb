class CreateRevenueOSSalesPipeline < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_deals do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :opportunity, null: true, index: false, foreign_key: { to_table: :revenue_os_opportunities }
      t.references :owner_user, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.string :prospect_name, null: true
      t.string :prospect_company, null: true
      t.string :stage, null: false, default: 'discovery'
      t.string :currency, null: false, default: 'NGN'
      t.bigint :value_minor, null: false, default: 0
      t.datetime :closed_at, null: true
      t.timestamps

      t.index :opportunity_id, unique: true, where: 'opportunity_id IS NOT NULL',
        name: 'index_revenue_os_deals_on_unique_opportunity_id'
      t.index [:business_id, :stage, :created_at],
        name: 'index_revenue_os_deals_on_biz_stage_created_at'
      t.check_constraint "stage IN ('discovery', 'proposal', 'negotiation', 'won', 'lost')",
        name: 'revenue_os_deals_stage_check'
      t.check_constraint 'value_minor >= 0',
        name: 'revenue_os_deals_value_minor_check'
    end

    create_table :revenue_os_engagement_notes do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :deal, null: false, foreign_key: { to_table: :revenue_os_deals }
      t.references :author_user, null: false, foreign_key: { to_table: :users }
      t.string :note_type, null: false
      t.text :body, null: false
      t.datetime :created_at, null: false

      t.index [:deal_id, :created_at],
        name: 'index_revenue_os_engagement_notes_on_deal_created_at'
      t.check_constraint(
        "note_type IN ('note', 'call_log', 'draft_email', 'draft_whatsapp', 'meeting_summary')",
        name: 'revenue_os_engagement_notes_type_check'
      )
    end
  end
end
