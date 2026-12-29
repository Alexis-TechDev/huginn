class CreateRevenueOSEcosystemSuite < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_agency_client_links do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :agency_business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :client_customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :client_business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.string :access_scope, null: false, default: 'read_only'
      t.string :status, null: false, default: 'active'
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.references :revoked_by_user, null: true, foreign_key: { to_table: :users }
      t.datetime :revoked_at, null: true
      t.timestamps
    end

    add_index :revenue_os_agency_client_links, [:agency_business_id, :client_business_id],
              unique: true, name: 'idx_ros_agency_links_agency_client_biz'
    add_check_constraint :revenue_os_agency_client_links,
                         "access_scope IN ('read_only', 'managed')",
                         name: 'chk_ros_agency_links_scope'
    add_check_constraint :revenue_os_agency_client_links,
                         "status IN ('active', 'revoked')",
                         name: 'chk_ros_agency_links_status'
    add_check_constraint :revenue_os_agency_client_links,
                         'agency_business_id <> client_business_id',
                         name: 'chk_ros_agency_links_distinct_biz'

    create_table :revenue_os_white_label_profiles do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }, index: { unique: true }
      t.string :brand_name, null: false
      t.string :custom_domain, null: true
      t.string :primary_color_hex, null: false, default: '#C9A227'
      t.string :accent_color_hex, null: false, default: '#111111'
      t.string :logo_url, null: true
      t.string :support_email, null: true
      t.boolean :powered_by_visible, null: false, default: true
      t.references :updated_by_user, null: true, foreign_key: { to_table: :users }
      t.timestamps
    end

    add_index :revenue_os_white_label_profiles, :custom_domain,
              unique: true, where: 'custom_domain IS NOT NULL',
              name: 'idx_ros_white_label_custom_domain'

    create_table :revenue_os_marketplace_templates do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :slug, null: false
      t.string :title, null: false
      t.string :category, null: false
      t.string :visibility, null: false, default: 'private'
      t.string :status, null: false, default: 'draft'
      t.text :description, null: true
      t.jsonb :payload, null: false, default: {}
      t.integer :install_count, null: false, default: 0
      t.datetime :published_at, null: true
      t.timestamps
    end

    add_index :revenue_os_marketplace_templates, [:business_id, :slug],
              unique: true, name: 'idx_ros_marketplace_templates_biz_slug'
    add_index :revenue_os_marketplace_templates, [:visibility, :status, :category],
              name: 'idx_ros_marketplace_templates_vis_status_cat'
    add_check_constraint :revenue_os_marketplace_templates,
                         "category IN ('brain_playbook', 'funnel_blueprint', 'content_pack', 'sales_sequence')",
                         name: 'chk_ros_marketplace_templates_category'
    add_check_constraint :revenue_os_marketplace_templates,
                         "visibility IN ('private', 'account', 'marketplace')",
                         name: 'chk_ros_marketplace_templates_visibility'
    add_check_constraint :revenue_os_marketplace_templates,
                         "status IN ('draft', 'published', 'archived')",
                         name: 'chk_ros_marketplace_templates_status'
    add_check_constraint :revenue_os_marketplace_templates,
                         'install_count >= 0',
                         name: 'chk_ros_marketplace_templates_installs_non_neg'

    create_table :revenue_os_api_keys do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.string :key_prefix, null: false
      t.string :token_digest, null: false
      t.jsonb :scopes, null: false, default: []
      t.string :status, null: false, default: 'active'
      t.datetime :expires_at, null: true
      t.datetime :last_used_at, null: true
      t.datetime :revoked_at, null: true
      t.timestamps
    end

    add_index :revenue_os_api_keys, :token_digest, unique: true, name: 'idx_ros_api_keys_token_digest'
    add_index :revenue_os_api_keys, [:business_id, :status], name: 'idx_ros_api_keys_biz_status'
    add_check_constraint :revenue_os_api_keys,
                         "status IN ('active', 'revoked')",
                         name: 'chk_ros_api_keys_status'

    create_table :revenue_os_webhook_endpoints do |t|
      t.references :customer_account, null: false, foreign_key: { to_table: :customer_accounts }
      t.references :business, null: false, foreign_key: { to_table: :lead_intelligence_businesses }
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }
      t.string :url, null: false
      t.string :signing_secret_prefix, null: false
      t.string :signing_secret_digest, null: false
      t.jsonb :events, null: false, default: []
      t.string :status, null: false, default: 'active'
      t.datetime :revoked_at, null: true
      t.timestamps
    end

    add_index :revenue_os_webhook_endpoints, [:business_id, :status], name: 'idx_ros_webhook_endpoints_biz_status'
    add_check_constraint :revenue_os_webhook_endpoints,
                         "status IN ('active', 'paused', 'revoked')",
                         name: 'chk_ros_webhook_endpoints_status'
  end
end
