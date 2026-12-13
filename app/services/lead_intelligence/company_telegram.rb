require 'net/http'

module LeadIntelligence
  class CompanyTelegram
    class Denied < StandardError; end
    class Integration < ActiveRecord::Base
      self.table_name = 'company_telegram_integrations'
      self.filter_attributes += [:sealed_token]
      has_many :destinations, class_name: 'LeadIntelligence::CompanyTelegram::Destination', dependent: :destroy
      has_many :audits, class_name: 'LeadIntelligence::CompanyTelegram::Audit'
    end
    class Destination < ActiveRecord::Base
      self.table_name = 'company_telegram_destinations'
      self.filter_attributes += [:chat_id]
    end
    class Audit < ActiveRecord::Base
      self.table_name = 'company_telegram_audits'
    end
    class DispatchClaim < ActiveRecord::Base
      self.table_name = 'company_telegram_dispatch_claims'
    end

    EVENTS = %w[lead_alert follow_up handoff].freeze
    DESTINATION_KINDS = %w[private group supergroup channel].freeze
    TOKEN_FORMAT = /\A[1-9]\d{0,15}:[A-Za-z0-9_-]{20,100}\z/
    OPERATIONS = %w[getMe getChat getChatMember sendMessage].freeze

    def self.snapshot(business, event, reviewer_id: nil)
      integration = Integration.find_by(business_id: business&.id, enabled: true)
      return unless integration&.verified_at && (event == 'test' || integration.preferences.include?(event))

      destinations = integration.destinations.where.not(verified_at: nil).order(:id).ids
      [integration.id, integration.revision, reviewer_id, destinations] if destinations.any?
    end

    def self.deliver(lead:, event:, snapshot:, due_at: nil, entry_id: nil, request: method(:request))
      return false unless snapshot && EVENTS.include?(event)

      sent = false
      snapshot.last.each do |destination_id|
        authorized = with_delivery_policy(lead.business) do
          business = Business.lock.find_by(key: lead.business, active: true)
          next unless business

          ids = [lead.user_id, snapshot[2]].uniq
          memberships = business.memberships.where(user_id: ids).order(:user_id).lock.index_by(&:user_id)
          users = User.where(id: ids).order(:id).lock.index_by(&:id)
          next unless memberships[lead.user_id] && users[lead.user_id]&.active_for_authentication?

          current = Lead.lock.find_by(id: lead.id, user_id: lead.user_id, business: lead.business)
          next unless current && !current.outreach_state['stopped']

          # An explicitly assigned reviewer must remain authorized. Do not fall back to the owner.
          reviewer_id = current.outreach_state['reviewer_id'] || current.user_id
          next unless snapshot[2].to_s == reviewer_id.to_s

          reviewer = memberships[reviewer_id.to_i]
          next unless reviewer && users[reviewer.user_id]&.active_for_authentication? && !reviewer.muted_channels.include?('telegram')
          next if current.outreach_state['reviewer_id'] && !reviewer.can_manage_sources?
          next if event == 'lead_alert' && !%w[hot warm].include?(current.priority)
          next if event == 'follow_up' && (current.next_follow_up_at != due_at || %w[converted lost archived not_interested].include?(current.status))
          next if event == 'handoff' && (!current.outreach_state['handoff'] || !current.outreach_state['consent_entry_id'] ||
            current.conversation_entries.where(kind: 'handoff').maximum(:id) != entry_id)

          connection = authorized_destination(business, event, snapshot, destination_id)
          next unless connection

          # Committing this one-shot claim is the authorization boundary.
          occurrence = entry_id || due_at&.utc&.iso8601(6) || 'initial'
          key = [current.id, event, occurrence, destination_id].join(':')
          next if DispatchClaim.exists?(delivery_key: key)

          DispatchClaim.create!(delivery_key: key)
          [*connection, message(current, event)]
        end
        next unless authorized

        credential, chat_id, message = authorized
        begin
          request.call(credential, 'sendMessage', chat_id: chat_id, text: message, protect_content: true)
          Audit.create!(integration_id: snapshot[0], action: "#{event}_delivered")
        rescue StandardError
          Audit.create!(integration_id: snapshot[0], action: "#{event}_unconfirmed")
          raise
        end
        sent = true
      end
      sent
    end

    def self.message(lead, event)
      origin = ENV.fetch('LEAD_CRM_URL', 'http://127.0.0.1:3000').delete_suffix('/')
      path = Rails.application.routes.url_helpers.lead_intelligence_path(lead, business: lead.business)
      "DFS Lead Intelligence · #{event.humanize}\nLead ##{lead.id} · #{lead.priority}\nReview: #{origin}#{path}"
    end
    private_class_method :message

    # Acquire communication controls before the caller takes company or lead locks.
    def self.with_delivery_policy(business_key)
      return if Integration.connection_pool.with_connection(&:transaction_open?)

      Integration.transaction do
        next unless CommunicationGateway::Stop.lock.find_by(name: 'global')&.stopped == false
        next if CommunicationGateway::Policy.lock.find_by(business: business_key)&.stopped?

        yield
      end
    end

    # Called inside with_delivery_policy, with the company already locked.
    def self.authorized_destination(business, event, snapshot, destination_id)
      return unless business.active?

      integration = Integration.lock.find_by(id: snapshot[0], revision: snapshot[1], business_id: business.id, enabled: true)
      return unless integration&.verified_at && (event == 'test' || integration.preferences.include?(event))

      destination = integration.destinations.where.not(verified_at: nil).find_by(id: destination_id)
      [token(integration), destination.chat_id] if destination
    end

    def self.seal_token(integration, token)
      IntegrationHub.payload_cipher.encrypt_and_sign(token, purpose: "telegram:#{integration.business_id}")
    end

    def self.token(integration)
      IntegrationHub.payload_cipher.decrypt_and_verify(integration.sealed_token, purpose: "telegram:#{integration.business_id}")
    end

    def self.request(token, operation, **parameters)
      raise Denied unless ENV['DFS_COMPANY_TELEGRAM_LIVE'] == 'true' && TOKEN_FORMAT.match?(token) && OPERATIONS.include?(operation)
      raise Denied if Integration.connection_pool.with_connection(&:transaction_open?)

      client = OutboundProxy.configure_net_http(Net::HTTP.new('api.telegram.org', 443, nil))
      client.use_ssl = true
      client.verify_mode = OpenSSL::SSL::VERIFY_PEER
      client.verify_hostname = true
      client.open_timeout = 5
      client.read_timeout = 5
      client.max_retries = 0
      request = Net::HTTP::Post.new("/bot#{token}/#{operation}")
      request.set_form_data(parameters)
      response = client.start { |http| http.request(request) }
      result = JSON.parse(response.body)
      raise Denied unless response.is_a?(Net::HTTPSuccess) && result.is_a?(Hash) && result['ok'] == true && result['result'].is_a?(Hash)

      result.fetch('result')
    rescue StandardError
      # HTTP exception details can contain the token-bearing request path.
      raise Denied, 'Telegram request could not be confirmed', cause: nil
    end

    def self.numeric_id(value)
      case value
      when Integer then value
      when /\A-?[1-9]\d{0,15}\z/ then Integer(value, 10)
      end
    end

    def self.matches_chat?(chat, id, kind)
      chat.is_a?(Hash) && numeric_id(chat['id']) == id && chat['type'] == kind
    end
  end
end
