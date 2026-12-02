class CreateMailboxIngestion < ActiveRecord::Migration[8.1]
  def change
    create_table :integration_mailboxes do |t|
      t.references :connection_record, null: false, foreign_key: {to_table: :integration_connections}
      t.string :provider, null: false
      t.string :account_id, null: false
      t.string :address, null: false
      t.boolean :enabled, default: false, null: false
      t.timestamps
      t.index [:connection_record_id, :account_id], unique: true
      t.check_constraint "provider IN ('fixture','gmail','microsoft_graph')"
    end
    create_table :integration_mail_threads do |t|
      t.references :mailbox, null: false, foreign_key: {to_table: :integration_mailboxes}
      t.string :provider_thread_id, null: false
      t.string :sellbird_thread_id, null: false
      t.string :sender, null: false
      t.references :mapping, null: false, foreign_key: {to_table: :integration_mappings}
      t.timestamps
      t.index [:mailbox_id, :provider_thread_id], unique: true
      t.index [:mailbox_id, :sellbird_thread_id], unique: true
    end
    create_table :integration_mail_messages do |t|
      t.references :mailbox, null: false, foreign_key: {to_table: :integration_mailboxes}
      t.string :provider_message_id, null: false
      t.string :provider_thread_id, null: false
      t.string :digest, null: false
      t.text :sealed_evidence
      t.datetime :expires_at, null: false
      t.string :status, null: false, default: 'stored'
      t.references :entry, foreign_key: {to_table: :lead_conversation_entries}
      t.timestamps
      t.index [:mailbox_id, :provider_message_id], unique: true
      t.check_constraint "status IN ('stored','ingested','quarantined','expired')"
    end
    create_table :integration_mail_matches do |t|
      t.references :event, null: false, index: {unique: true}, foreign_key: {to_table: :integration_events}
      t.references :message, foreign_key: {to_table: :integration_mail_messages}
      t.string :status, null: false
      t.string :reason
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    reversible do |direction|
      direction.up do
        execute <<~SQL
          CREATE FUNCTION protect_mail_identity() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF NEW.mailbox_id <> OLD.mailbox_id OR NEW.provider_message_id <> OLD.provider_message_id
              OR NEW.provider_thread_id <> OLD.provider_thread_id OR NEW.digest <> OLD.digest THEN
              RAISE EXCEPTION 'Immutable mailbox message identity';
            END IF;
            RETURN NEW;
          END $$;
          CREATE TRIGGER protect_mail_identity BEFORE UPDATE ON integration_mail_messages
            FOR EACH ROW EXECUTE FUNCTION protect_mail_identity();
          CREATE FUNCTION check_mail_thread_scope() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF NOT EXISTS (
              SELECT 1 FROM integration_mailboxes b JOIN integration_mappings m
                ON m.connection_record_id = b.connection_record_id
              WHERE b.id = NEW.mailbox_id AND m.id = NEW.mapping_id
            ) THEN RAISE EXCEPTION 'Mailbox mapping scope mismatch'; END IF;
            RETURN NEW;
          END $$;
          CREATE TRIGGER check_mail_thread_scope BEFORE INSERT OR UPDATE ON integration_mail_threads
            FOR EACH ROW EXECUTE FUNCTION check_mail_thread_scope();
        SQL
      end
      direction.down do
        execute 'DROP TRIGGER IF EXISTS check_mail_thread_scope ON integration_mail_threads; DROP FUNCTION IF EXISTS check_mail_thread_scope(); DROP TRIGGER IF EXISTS protect_mail_identity ON integration_mail_messages; DROP FUNCTION IF EXISTS protect_mail_identity();'
      end
    end
  end
end
