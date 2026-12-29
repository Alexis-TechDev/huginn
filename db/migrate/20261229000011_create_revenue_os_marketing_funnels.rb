class CreateRevenueOSMarketingFunnels < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_campaigns do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.string :channel, null: false
      t.string :objective, null: false
      t.string :status, null: false, default: 'draft'
      t.string :currency, null: false, default: 'NGN'
      t.bigint :budget_minor, null: false, default: 0
      t.datetime :starts_at, null: true
      t.datetime :ends_at, null: true
      t.timestamps

      t.index [:business_id, :status, :created_at],
        name: 'index_revenue_os_campaigns_on_biz_status_created'
      t.check_constraint(
        "channel IN ('organic_search', 'social', 'email', 'referral', 'partner', 'paid_ads', 'event')",
        name: 'revenue_os_campaigns_channel_check'
      )
      t.check_constraint(
        "objective IN ('lead_generation', 'awareness', 'consultation_bookings', 'product_launch', 'retention')",
        name: 'revenue_os_campaigns_objective_check'
      )
      t.check_constraint(
        "status IN ('draft', 'active', 'paused', 'completed')",
        name: 'revenue_os_campaigns_status_check'
      )
      t.check_constraint 'budget_minor >= 0',
        name: 'revenue_os_campaigns_budget_minor_check'
    end

    create_table :revenue_os_funnels do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :campaign, null: true, foreign_key: { to_table: :revenue_os_campaigns }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :slug, null: false
      t.string :name, null: false
      t.string :funnel_type, null: false
      t.string :headline, null: false
      t.string :cta_text, null: false
      t.string :status, null: false, default: 'draft'
      t.datetime :published_at, null: true
      t.timestamps

      t.index [:business_id, :slug], unique: true,
        name: 'index_revenue_os_funnels_on_biz_slug'
      t.check_constraint(
        "funnel_type IN ('landing_page', 'lead_magnet', 'webinar', 'consultation_booking')",
        name: 'revenue_os_funnels_type_check'
      )
      t.check_constraint(
        "status IN ('draft', 'published', 'archived')",
        name: 'revenue_os_funnels_status_check'
      )
    end

    create_table :revenue_os_inbound_submissions do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :funnel, null: false, foreign_key: { to_table: :revenue_os_funnels }
      t.references :opportunity, null: true, foreign_key: { to_table: :revenue_os_opportunities }
      t.string :prospect_name, null: false
      t.string :prospect_company, null: true
      t.string :prospect_email, null: true
      t.string :location_text, null: true
      t.text :message, null: false
      t.datetime :created_at, null: false

      t.index [:funnel_id, :created_at],
        name: 'index_revenue_os_inbound_submissions_on_funnel_created'
    end
  end
end
