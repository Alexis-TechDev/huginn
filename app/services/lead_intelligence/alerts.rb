require 'net/http'

module LeadIntelligence
  class Alerts
    class Rejected < StandardError; end

    CHANNEL_SETTINGS = {'telegram' => 'LEAD_TELEGRAM_CHAT_ID', 'email' => 'LEAD_ALERT_EMAIL'}.freeze
    REJECTIONS = [Rejected, Net::SMTPFatalError, Net::SMTPAuthenticationError].freeze

    def self.destination(business, channel)
      key = CHANNEL_SETTINGS.fetch(channel)
      return ENV["#{key}_#{business.upcase}"].presence unless Lead::BUSINESSES.include?(business)
      ENV["#{key}_#{business.upcase}"].presence || ENV[key].presence
    end

    def self.configured?(business, channel)
      required = channel == 'telegram' ? 'LEAD_TELEGRAM_BOT_TOKEN' : 'EMAIL_FROM_ADDRESS'
      ENV[required].present? && destination(business, channel).present?
    end

    def self.message(lead)
      business = lead.business_record&.name || lead.business.humanize
      origin = ENV.fetch('LEAD_CRM_URL', 'http://localhost:3000').delete_suffix('/')
      origin = origin.sub(%r{\Ahttp://localhost(?=[:/]|\z)}, 'http://127.0.0.1')
      path = Rails.application.routes.url_helpers.lead_intelligence_path(lead)
      ["DFS Lead Intelligence", "#{lead.priority.upcase} | #{business} | #{lead.score}/100", lead.title, "Opportunity: #{lead.intent}",
       lead.content.squish.first(600), "Urgency: #{lead.analysis_details['urgency'].presence || 'Not stated'}",
       "Location: #{lead.location.presence || lead.analysis_details['location'].presence || 'Not stated'}",
       "Outreach: #{lead.outreach_state['stopped'] ? 'Stopped' : lead.outreach_state['human_controlled'] ? 'Human controlled' : 'Awaiting human approval'}",
       "Platform: #{lead.source}", "Source: #{lead.source_url}", "Review: #{origin}#{path}"].compact.join("\n")
    end

    def self.deliver(lead)
      membership = lead.user.lead_intelligence_memberships.joins(:business)
        .find_by(lead_intelligence_businesses: {key: lead.business, active: true})
      return unless membership && lead.user.active_for_authentication?

      channels = CHANNEL_SETTINGS.keys.select { |channel| configured?(lead.business, channel) } - membership.muted_channels
      channels.each do |channel|
        attempt = lead.with_lock do
          next unless %w[hot warm].include?(lead.priority)
          next if lead.notified_at && lead.alert_status.empty? # legacy delivery
          next if lead.alert_status.key?(channel)

          lead.update!(alert_status: lead.alert_status.merge(channel => 'claimed'))
          AlertDelivery.create!(lead: lead, channel: channel, state: 'claimed')
        end
        next unless attempt

        begin
          if channel == 'telegram'
            telegram(message(lead), chat_id: destination(lead.business, 'telegram'))
          else
            LeadIntelligenceMailer.alert(lead.id, lead.user_id).deliver_now
          end
        rescue StandardError => error
          state = REJECTIONS.any? { |type| error.is_a?(type) } ? 'failed' : 'unconfirmed'
          Rails.logger.error("Lead #{lead.id} #{channel} delivery #{state} (#{error.class})")
          finish(lead, attempt, state, error.class.name)
          next
        end
        finish(lead, attempt, 'sent')
      end
    end

    def self.finish(lead, attempt, state, error_class = nil)
      lead.with_lock do
        attempt.update!(state: state, error_class: error_class)
        attributes = {alert_status: lead.alert_status.merge(attempt.channel => state)}
        attributes[:notified_at] = Time.current if state == 'sent'
        lead.update!(attributes)
      end
    end
    private_class_method :finish

    def self.telegram(message, chat_id: ENV.fetch('LEAD_TELEGRAM_CHAT_ID'))
      uri = URI("https://api.telegram.org/bot#{ENV.fetch('LEAD_TELEGRAM_BOT_TOKEN')}/sendMessage")
      request = Net::HTTP::Post.new(uri)
      links = message.scan(/^(?:Source|Review): (https?:\/\/[^\s]+)$/).flatten.map do |url|
        offset = message.rindex(url)
        {type: 'text_link', offset: message[0...offset].encode('UTF-16LE').bytesize / 2,
         length: url.encode('UTF-16LE').bytesize / 2, url: url}
      end
      request.set_form_data(chat_id: chat_id, text: message, entities: links.to_json, disable_web_page_preview: 'true')
      client = OutboundProxy.configure_net_http(Net::HTTP.new(uri.host, uri.port))
      client.use_ssl = true
      client.open_timeout = 5
      client.read_timeout = 10
      response = client.start { |http| http.request(request) }
      raise IOError, 'Telegram returned a server error' if response.is_a?(Net::HTTPServerError)
      raise Rejected unless response.is_a?(Net::HTTPSuccess) && JSON.parse(response.body)['ok'] == true
    end
  end
end
