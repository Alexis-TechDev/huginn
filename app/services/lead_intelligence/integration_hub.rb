module LeadIntelligence
  # Internal application boundary. The only supported capability observes signed events.
  class IntegrationHub
    class Denied < StandardError; end
    class InvalidEvent < StandardError; end
    class Conflict < StandardError; end

    class ConnectionRecord < ActiveRecord::Base
      self.table_name = 'integration_connections'
    end

    class Capability < ActiveRecord::Base
      self.table_name = 'integration_capabilities'
    end

    class Mapping < ActiveRecord::Base
      self.table_name = 'integration_mappings'
    end

    class Inbox < ActiveRecord::Base
      self.table_name = 'integration_events'
    end

    class Audit < ActiveRecord::Base
      self.table_name = 'integration_audits'
      def readonly?
        persisted?
      end
    end

    IDENTIFIER = /\A[a-zA-Z0-9_.:-]{1,128}\z/

    def self.payload_cipher
      key = Rails.application.key_generator.generate_key('dfs-integration-evidence-v1', 32)
      ActiveSupport::MessageEncryptor.new(key, cipher: 'aes-256-gcm', serializer: JSON)
    end

    def self.manage!(actor, business)
      membership = Membership.joins(:business).find_by(user_id: actor.id, lead_intelligence_businesses: {key: business, active: true})
      raise Denied unless actor.active_for_authentication? && membership&.can_manage_sources?
    end

    def self.register!(actor:, business:, credential_id:)
      ConnectionRecord.transaction do
        manage!(actor, business)
        credential = actor.user_credentials.where(mode: 'text').select(:id).find(credential_id)
        connection = ConnectionRecord.create!(business: business, provider: 'sellbird', user_credential_id: credential.id)
        Capability.create!(connection_record_id: connection.id, name: 'observe_events')
        Audit.create!(connection_record_id: connection.id, actor_id: actor.id, action: 'registered')
        connection.public_id
      end
    end

    def self.receive!(public_id:, raw:, headers:, now: Time.current)
      raise InvalidEvent unless raw.is_a?(String) && raw.bytesize <= 65_536
      connection = ConnectionRecord.find_by!(public_id: public_id)
      connection.with_lock do
        raise Denied unless connection.enabled? && connection.provider == 'sellbird'
        credential = UserCredential.find(connection.user_credential_id)
        manage!(credential.user, connection.business)
        signature = /\At=(\d{1,12}),v1=([a-f0-9]{64})\z/.match(headers['Sellbird-Signature'].to_s)
        raise Denied unless credential.mode == 'text' && credential.credential_value.present? && signature &&
          (now.to_i - signature[1].to_i).abs <= 300
        mac = OpenSSL::HMAC.hexdigest('SHA256', credential.credential_value, "#{signature[1]}.#{raw}")
        raise Denied unless ActiveSupport::SecurityUtils.secure_compare(mac, signature[2])
        payload = JSON.parse(raw)
        raise InvalidEvent unless payload.is_a?(Hash)
        id, type = payload.values_at('id', 'type')
        raise InvalidEvent unless IDENTIFIER.match?(id.to_s) && id.is_a?(String) && IDENTIFIER.match?(type.to_s) &&
          type.is_a?(String) && headers['Sellbird-Event'] == type && headers['Sellbird-Delivery'] == id
        events = Inbox.where(connection_record_id: connection.id)
        digest = Digest::SHA256.hexdigest(raw)
        existing = events.find_by(external_id: id)
        if existing
          return :duplicate if existing.digest == digest
          existing.update!(status: 'quarantined', reason: 'altered_replay', retry_at: nil)
          Audit.create!(connection_record_id: connection.id, external_id: id, action: 'altered_replay')
          return :conflict
        end
        person = payload['data'].is_a?(Hash) && payload['data']['person']
        person = person.is_a?(Hash) ? person['id'] : nil
        supported = payload['api_version'] == '2026-11-22' && type == 'reply.received' && person.is_a?(String) && IDENTIFIER.match?(person)
        sealed = payload_cipher.encrypt_and_sign(Base64.strict_encode64(raw), purpose: "#{connection.public_id}:#{id}")
        events.create!(external_id: id, event_type: type, person_id: supported ? person : nil, digest: digest, sealed_payload: sealed,
          status: supported ? 'pending' : 'quarantined', reason: supported ? nil : 'unsupported_contract')
        Audit.create!(connection_record_id: connection.id, external_id: id, action: supported ? 'received' : 'unsupported_contract')
        supported ? :accepted : :quarantined
      end
    rescue JSON::ParserError
      raise InvalidEvent
    end

    def initialize(actor:, business:, public_id:)
      @actor, @business, @public_id = actor, business, public_id
    end

    def enable!(enabled)
      raise ArgumentError unless [true, false].include?(enabled)
      authorized do |connection|
        connection.update!(enabled: enabled)
        audit(connection, enabled ? 'enabled' : 'disabled')
      end
    end

    def evidence!(external_id)
      authorized do |connection|
        event = Inbox.find_by!(connection_record_id: connection.id, external_id: external_id)
        encoded = self.class.payload_cipher.decrypt_and_verify(event.sealed_payload, purpose: "#{connection.public_id}:#{external_id}")
        raise InvalidEvent unless encoded
        audit(connection, 'evidence_read', external_id)
        Base64.strict_decode64(encoded)
      end
    end

    def map_lead!(external_id, lead_id)
      raise InvalidEvent unless external_id.is_a?(String) && IDENTIFIER.match?(external_id)
      authorized do |connection|
        lead = Lead.where(business: @business).find(lead_id)
        mappings = Mapping.where(connection_record_id: connection.id)
        existing = mappings.find_by(external_id: external_id)
        next existing if existing && existing.lead_id == lead.id
        raise Conflict if existing || mappings.exists?(lead_id: lead.id)
        mapping = mappings.create!(business: @business, external_id: external_id, lead_id: lead.id)
        audit(connection, 'mapped', external_id)
        mapping
      end
    end

    def process!(external_id, now: Time.current)
      authorized do |connection|
        raise Denied unless connection.enabled?
        event = Inbox.find_by!(connection_record_id: connection.id, external_id: external_id)
        next event.status unless %w[pending retry].include?(event.status)
        next 'retry' if event.retry_at && event.retry_at > now
        mapped = Mapping.exists?(connection_record_id: connection.id, external_id: event.person_id)
        attempts = event.attempts + 1
        status = if mapped
                   'processed'
                 elsif attempts >= 5
                   'quarantined'
                 else
                   'retry'
                 end
        event.update!(status: status, reason: mapped ? nil : 'missing_mapping', attempts: attempts,
          processed_at: mapped ? now : nil, retry_at: status == 'retry' ? now + (2 ** attempts).minutes : nil)
        Capability.find_by!(connection_record_id: connection.id, name: 'observe_events').update!(
          health: mapped ? 'healthy' : 'degraded', checked_at: now)
        audit(connection, status, external_id)
        status
      end
    end

    def reconcile!(external_id)
      authorized do |connection|
        event = Inbox.find_by!(connection_record_id: connection.id, external_id: external_id)
        raise Conflict unless event.reason == 'missing_mapping' && Mapping.exists?(connection_record_id: connection.id, external_id: event.person_id)
        event.update!(status: 'pending', reason: nil, retry_at: nil)
        audit(connection, 'reconciled', external_id)
      end
    end

    private

    def authorized
      connection = ConnectionRecord.find_by!(public_id: @public_id, business: @business)
      connection.with_lock do
        self.class.manage!(@actor, @business)
        yield connection
      end
    end

    def audit(connection, action, id = nil)
      Audit.create!(connection_record_id: connection.id, actor_id: @actor.id, action: action, external_id: id)
    end
  end
end
