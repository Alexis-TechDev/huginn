abort 'rehearsal only' unless ActiveRecord::Base.connection_db_config.database.start_with?('rehearsal_') && ENV['DATABASE_HOST'] == 'dfs3f-rehearsal-20261202'
connection = ActiveRecord::Base.connection
raise 'Invalid constraints' unless connection.select_value('SELECT count(*) FROM pg_constraint WHERE NOT convalidated').to_i.zero?
raise 'Invalid indexes' unless connection.select_value('SELECT count(*) FROM pg_index WHERE NOT indisvalid OR NOT indisready').to_i.zero?
required = %w[integration_connections integration_mappings integration_events integration_mailboxes integration_mail_threads integration_mail_messages integration_mail_matches ai_business_policies ai_model_profiles ai_generation_requests communication_policies communication_intents communication_outbox]
required.each { |table| raise "Missing unique index #{table}" unless connection.indexes(table).any?(&:unique) }
raise 'Global stop not initialized' unless LeadIntelligence::CommunicationGateway::Stop.find_by!(name:'global').stopped
Dir.mktmpdir('dfs-migration-failure') do |directory|
  File.write(File.join(directory,'20261202000003_rehearsal_failure.rb'), <<~RUBY)
    class RehearsalFailure < ActiveRecord::Migration[8.1]
      def change
        create_table :phase3f_rollback_probe
        raise 'injected migration failure'
      end
    end
  RUBY
  begin
    ActiveRecord::MigrationContext.new(directory).up
    raise 'Failure injection did not execute'
  rescue StandardError => e
    raise unless e.message.include?('injected migration failure')
  end
end
raise 'DDL not rolled back' if connection.table_exists?('phase3f_rollback_probe')
raise 'Failed version persisted' if connection.select_value("SELECT count(*) FROM schema_migrations WHERE version='20261202000003'").to_i != 0
key = LeadIntelligence::IntegrationHub.payload_cipher
sealed = key.encrypt_and_sign('synthetic recovery evidence',purpose:'phase3f')
raise unless key.decrypt_and_verify(sealed,purpose:'phase3f') == 'synthetic recovery evidence'
UserCredential.find_each { |credential| raise 'Unreadable credential' unless credential.credential_value.is_a?(String) }
puts 'PASS schema constraints, unique indexes, failed migration rollback, key round trip and credential readability (values withheld)'
