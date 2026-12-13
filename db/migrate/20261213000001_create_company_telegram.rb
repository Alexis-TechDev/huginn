class CreateCompanyTelegram < ActiveRecord::Migration[8.1]
  def change
    create_table :company_telegram_integrations do |t|
      t.references :business, null: false, index: {unique: true},
        foreign_key: {to_table: :lead_intelligence_businesses}
      t.text :sealed_token
      t.bigint :bot_id
      t.string :display_name
      t.string :username
      t.boolean :enabled, default: false, null: false
      t.bigint :revision, default: 0, null: false
      t.jsonb :preferences, default: [], null: false
      t.datetime :verified_at
      t.datetime :last_verification_at
      t.timestamps
      t.index :bot_id, unique: true
    end

    create_table :company_telegram_destinations do |t|
      t.references :integration, null: false, foreign_key: {to_table: :company_telegram_integrations}
      t.bigint :chat_id, null: false
      t.string :kind, null: false
      t.datetime :verified_at
      t.timestamps
      t.index :chat_id, unique: true
    end

    create_table :company_telegram_audits do |t|
      t.references :integration, null: false, foreign_key: {to_table: :company_telegram_integrations}
      t.references :actor, foreign_key: {to_table: :users}
      t.string :action, null: false
      t.timestamps
    end
  end
end
