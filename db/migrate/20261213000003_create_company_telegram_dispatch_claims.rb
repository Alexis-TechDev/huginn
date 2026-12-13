class CreateCompanyTelegramDispatchClaims < ActiveRecord::Migration[8.1]
  def change
    create_table :company_telegram_dispatch_claims do |t|
      t.string :delivery_key, null: false, index: { unique: true }
      t.timestamps
    end
  end
end
