class CreateAiProviderManagement < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_business_policies do |t|
      t.string :business, null: false, index: {unique: true}
      t.jsonb :providers, null: false, default: ['ollama']
      t.jsonb :models, null: false, default: {'ollama'=>['qwen2.5:1.5b']}
      t.integer :monthly_requests, null: false, default: 100
      t.bigint :monthly_budget_microusd, null: false, default: 0
      t.timestamps
      t.check_constraint 'monthly_requests >= 0 AND monthly_budget_microusd >= 0'
    end
    add_foreign_key :ai_business_policies, :lead_intelligence_businesses, column: :business, primary_key: :key
    create_table :ai_model_profiles do |t|
      t.references :policy, null: false, foreign_key: {to_table: :ai_business_policies}
      t.string :name, null: false
      t.string :provider, null: false, default: 'ollama'
      t.string :model, null: false, default: 'qwen2.5:1.5b'
      t.jsonb :tasks, null: false, default: ['summarize']
      t.boolean :enabled, null: false, default: false
      t.integer :rank, null: false, default: 0
      t.integer :max_output_tokens, null: false, default: 256
      t.bigint :estimated_microusd, null: false, default: 0
      t.references :user_credential, foreign_key: true
      t.references :agent, foreign_key: true
      t.timestamps
      t.index [:policy_id, :name], unique: true
      t.check_constraint "provider IN ('ollama','openai','anthropic') AND rank >= 0 AND max_output_tokens BETWEEN 1 AND 2048 AND estimated_microusd >= 0"
    end
    create_table :ai_generation_requests do |t|
      t.references :policy, null: false, foreign_key: {to_table: :ai_business_policies}
      t.string :key, null: false
      t.string :digest, null: false
      t.string :status, null: false, default: 'reserved'
      t.bigint :reserved_microusd, null: false, default: 0
      t.text :sealed_result
      t.jsonb :usage, null: false, default: {}
      t.timestamps
      t.index [:policy_id, :key], unique: true
      t.check_constraint "status IN ('reserved','succeeded','failed','denied') AND reserved_microusd >= 0"
    end
    create_table :ai_provider_audits do |t|
      t.references :policy, null: false, foreign_key: {to_table: :ai_business_policies}
      t.references :actor, null: false, foreign_key: {to_table: :users}
      t.string :action, null: false
      t.string :provider
      t.string :model
      t.datetime :created_at, null: false
    end
  end
end
