module LeadIntelligence
  class MailboxIngestion
    class Invalid < StandardError; end

    class Mailbox < ActiveRecord::Base
      self.table_name = 'integration_mailboxes'
    end
    class ThreadRecord < ActiveRecord::Base
      self.table_name = 'integration_mail_threads'
    end
    class Message < ActiveRecord::Base
      self.table_name = 'integration_mail_messages'
      attr_readonly :mailbox_id, :provider_message_id, :provider_thread_id, :digest
    end
    class Match < ActiveRecord::Base
      self.table_name = 'integration_mail_matches'
    end

    # Implementations return complete normalized envelopes using read-only provider scopes.
    class Reader
      def read_thread(account_id:, thread_id:)
        raise NotImplementedError
      end
    end

    # Explicit fixture reader. No network client or credentials are accepted.
    class FixtureReader < Reader
      def initialize(account_id:, messages:)
        @account_id, @messages = account_id, messages.deep_dup.freeze
      end
      def read_thread(account_id:, thread_id:)
        raise Invalid unless account_id == @account_id
        @messages.select { |m| m.fetch('thread_id') == thread_id }.deep_dup
      end
    end

    def initialize(actor:, business:, connection_id:)
      @actor, @business, @connection_id = actor, business, connection_id
    end

    def register!(account_id:, address:)
      locked do |connection|
        raise Invalid unless token?(account_id) && address.match?(URI::MailTo::EMAIL_REGEXP)
        mailbox = Mailbox.create!(connection_record_id: connection.id, provider: 'fixture', account_id: account_id,
          address: address.downcase, enabled: true)
        audit(connection, 'mailbox_registered')
        mailbox.id
      end
    end

    def bind!(mailbox_id:, provider_thread_id:, sellbird_thread_id:, person_id:, sender:)
      locked do |connection|
        box = Mailbox.find_by!(id: mailbox_id, connection_record_id: connection.id)
        mapping = IntegrationHub::Mapping.find_by!(connection_record_id: connection.id, external_id: person_id)
        raise Invalid unless token?(provider_thread_id) && token?(sellbird_thread_id) && sender.match?(URI::MailTo::EMAIL_REGEXP)
        ThreadRecord.create!(mailbox_id: box.id, mapping_id: mapping.id, provider_thread_id: provider_thread_id,
          sellbird_thread_id: sellbird_thread_id, sender: sender.downcase)
        audit(connection, 'mail_thread_bound')
      end
    end

    def ingest!(mailbox_id:, event_id:, reader:)
      raise Invalid unless reader.instance_of?(FixtureReader)
      locked do |connection|
        box = Mailbox.find_by!(id: mailbox_id, connection_record_id: connection.id, enabled: true, provider: 'fixture')
        event = IntegrationHub::Inbox.find_by!(id: event_id, connection_record_id: connection.id)
        match = Match.find_or_create_by!(event_id: event.id) { |r| r.status = 'pending' }
        if match.message_id && !Message.exists?(id: match.message_id, mailbox_id: box.id)
          raise Invalid
        end
        if event.reason == 'altered_replay' || event.reason == 'unsupported_contract'
          next quarantine(connection, match, 'invalid_event')
        end
        next match.status if match.status == 'ingested'
        match.increment!(:attempts)
        payload = JSON.parse(Base64.strict_decode64(IntegrationHub.payload_cipher.decrypt_and_verify(
          event.sealed_payload, purpose: "#{connection.public_id}:#{event.external_id}")))
        data = payload.fetch('data')
        thread = ThreadRecord.find_by(mailbox_id: box.id, sellbird_thread_id: data['conversation_id'])
        next quarantine(connection, match, 'missing_thread') unless thread
        mapping = IntegrationHub::Mapping.find_by!(id: thread.mapping_id, connection_record_id: connection.id, business: @business)
        next quarantine(connection, match, 'wrong_person') unless mapping.external_id == event.person_id &&
          data.dig('person', 'email').to_s.downcase == thread.sender
        envelopes = reader.read_thread(account_id: box.account_id, thread_id: thread.provider_thread_id)
        raise Invalid unless envelopes.is_a?(Array) && envelopes.size <= 200
        candidates = []
        envelopes.each do |envelope|
          validate!(envelope, box, thread)
          digest = Digest::SHA256.hexdigest(JSON.generate(envelope.sort.to_h))
          message = Message.find_by(mailbox_id: box.id, provider_message_id: envelope['id'])
          if message && message.digest != digest
            message.update!(status: 'quarantined')
            next
          end
          message ||= Message.create!(mailbox_id: box.id, provider_message_id: envelope['id'],
            provider_thread_id: envelope['thread_id'], digest: digest, expires_at: 30.days.from_now,
            sealed_evidence: IntegrationHub.payload_cipher.encrypt_and_sign(envelope, purpose: "mail:#{box.id}:#{envelope['id']}"))
          next if message.expires_at <= Time.current || %w[quarantined expired].include?(message.status)
          next if envelope['forwarded'] || envelope['from'].downcase != thread.sender
          candidates << [message, envelope] if envelope['text'].first(4000) == data['text']
        end
        candidates.uniq! { |message, _| message.id }
        next quarantine(connection, match, candidates.empty? ? 'missing_message' : 'ambiguous_message') unless candidates.one?
        message, envelope = candidates.first
        lead = Lead.find_by!(id: mapping.lead_id, business: @business)
        lead.with_lock do
          unless message.entry_id
            # Direct history insertion has no qualification job or outbound callback.
            entry = lead.conversation_entries.create!(kind: 'inbound', channel: 'email',
              reference: "mail-#{box.id}-#{Digest::SHA256.hexdigest(envelope['id'])}", body: envelope['text'])
            state = lead.outreach_state.deep_dup
            state['human_controlled'] = true
            state['modes'] = (state['modes'] || {}).merge('email' => 'draft_only')
            if envelope['text'].match?(Outreach::STOP)
              state['stopped'] = true
              state.delete('consent_entry_id')
              state.delete('handoff')
            end
            lead.update!(outreach_state: state, approved_draft: nil, approved_at: nil)
            message.update!(entry_id: entry.id, status: 'ingested')
          end
          match.update!(message_id: message.id, status: 'ingested', reason: nil)
          audit(connection, 'mail_ingested', event.external_id)
        end
        'ingested'
      end
    end

    def expire!
      locked do |connection|
        ids = Mailbox.where(connection_record_id: connection.id).select(:id)
        count = Message.where(mailbox_id: ids).where('expires_at <= ?', Time.current).where.not(sealed_evidence: nil)
          .update_all(sealed_evidence: nil, status: 'expired')
        audit(connection, 'mail_evidence_expired')
        count
      end
    end

    private

    def token?(value)
      value.is_a?(String) && value.match?(/\A[a-zA-Z0-9_.:@<>-]{1,250}\z/)
    end

    def validate!(m, box, thread)
      raise Invalid unless m.is_a?(Hash) && token?(m['id']) && m['account_id'] == box.account_id &&
        m['thread_id'] == thread.provider_thread_id && token?(m['internet_message_id']) &&
        m['from'].is_a?(String) && m['from'].match?(URI::MailTo::EMAIL_REGEXP) &&
        m['to'].is_a?(Array) && m['to'].map(&:downcase).include?(box.address) &&
        m['text'].is_a?(String) && m['text'].present? && m['text'].size <= 8000 &&
        [true, false].include?(m['forwarded']) && m['attachments'].is_a?(Array) &&
        m['subject'].is_a?(String) && m['references'].is_a?(Array) && m['cc'].is_a?(Array) &&
        m['in_reply_to'].is_a?(String) &&
        JSON.generate(m).bytesize <= 131_072
      Time.iso8601(m.fetch('received_at'))
      Time.iso8601(m.fetch('sent_at'))
    end

    def locked
      connection = IntegrationHub::ConnectionRecord.find_by!(id: @connection_id, business: @business, enabled: true)
      connection.with_lock do
        IntegrationHub.manage!(@actor, @business)
        yield connection
      end
    end

    def audit(connection, action, id = nil)
      IntegrationHub::Audit.create!(connection_record_id: connection.id, actor_id: @actor.id, action: action, external_id: id)
    end

    def quarantine(connection, match, reason)
      match.update!(status: 'quarantined', reason: reason)
      audit(connection, 'mail_quarantined')
      'quarantined'
    end
  end
end
