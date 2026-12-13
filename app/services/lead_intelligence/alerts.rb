require 'net/http'

module LeadIntelligence
  class Alerts
    class Rejected < StandardError; end

    REJECTIONS = [Rejected, Net::SMTPFatalError, Net::SMTPAuthenticationError].freeze

    def self.destination(business, channel)
      return unless channel == 'email'

      key = 'LEAD_ALERT_EMAIL'
      return ENV["#{key}_#{business.upcase}"].presence unless Lead::BUSINESSES.include?(business)
      ENV["#{key}_#{business.upcase}"].presence || ENV[key].presence
    end

    def self.configured?(business, channel)
      return CompanyTelegram.snapshot(Business.find_by(key: business), 'test').present? if channel == 'telegram'

      ENV['EMAIL_FROM_ADDRESS'].present? && destination(business, channel).present?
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

      reviewer_id = lead.outreach_state['reviewer_id'] || lead.user_id
      telegram_snapshot = CompanyTelegram.snapshot(membership.business, 'lead_alert', reviewer_id: reviewer_id)
      channels = []
      channels << 'email' if configured?(lead.business, 'email')
      channels << 'telegram' if telegram_snapshot
      channels -= membership.muted_channels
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
            delivered = CompanyTelegram.deliver(lead: lead, event: 'lead_alert', snapshot: telegram_snapshot)
            unless delivered
              finish(lead, attempt, 'denied')
              next
            end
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

  end
end
