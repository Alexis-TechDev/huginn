class CreateAiProviderGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_provider_grants do |t|
      t.references :policy, null: false, foreign_key: {to_table: :ai_business_policies}
      t.references :agent, foreign_key: true
      t.references :user_credential, foreign_key: true
      t.references :granted_by, null: false, foreign_key: {to_table: :users}
      t.string :provider, null: false
      t.string :model, null: false
      t.string :configuration_digest
      t.timestamps
      t.index [:policy_id, :provider, :model, :agent_id], unique: true, where: 'agent_id IS NOT NULL'
      t.index [:policy_id, :provider, :model, :user_credential_id], unique: true, where: 'user_credential_id IS NOT NULL'
      t.check_constraint "(provider = 'ollama' AND agent_id IS NOT NULL AND user_credential_id IS NULL) OR " \
        "(provider IN ('openai','anthropic') AND agent_id IS NULL AND user_credential_id IS NOT NULL)"
    end
  end
end
