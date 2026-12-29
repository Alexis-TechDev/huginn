class CreateRevenueOSContentAssets < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_content_assets do |t|
      t.references :customer_account, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :campaign, null: true, foreign_key: { to_table: :revenue_os_campaigns }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.references :approved_by_user, null: true, foreign_key: { to_table: :users }
      t.string :content_type, null: false
      t.string :channel, null: false
      t.string :title, null: false
      t.text :body, null: false
      t.string :status, null: false, default: 'draft'
      t.jsonb :brain_context_snapshot, null: false, default: {}
      t.datetime :approved_at, null: true
      t.datetime :scheduled_for, null: true
      t.timestamps

      t.index [:business_id, :status, :scheduled_for],
        name: 'index_revenue_os_content_assets_on_biz_status_sched'
      t.check_constraint(
        "content_type IN ('social_post', 'blog_article', 'email_copy', 'ad_copy', 'landing_copy', 'video_script')",
        name: 'revenue_os_content_assets_type_check'
      )
      t.check_constraint(
        "channel IN ('linkedin', 'instagram', 'x', 'blog', 'email', 'youtube', 'landing_page')",
        name: 'revenue_os_content_assets_channel_check'
      )
      t.check_constraint(
        "status IN ('draft', 'approved', 'scheduled', 'archived')",
        name: 'revenue_os_content_assets_status_check'
      )
    end
  end
end
