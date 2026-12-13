module Agents
  class LeadFollowUpAgent < Agent
    cannot_receive_events!
    cannot_create_events!
    default_schedule 'every_5m'
    description 'Checks due CRM follow-ups for this account. Telegram requires a verified company integration. Email uses the reviewer account address and configured SMTP sender. Business mute controls apply.'

    def default_options
      {}
    end

    def working?
      last_check_at.present? && last_check_at > 15.minutes.ago && !recent_error_logs?
    end

    def check
      return unless user.active_for_authentication?
      memberships = user.lead_intelligence_memberships.includes(:business)
      terminal = %w[converted lost archived not_interested]
      examined = 0
      memberships.each do |membership|
        next unless membership.business.active?
        user.lead_intelligence_leads.where(business: membership.business.key)
          .where.not(status: terminal).where(next_follow_up_at: ..Time.current).find_each do |lead|
          due = lead.next_follow_up_at
          next unless due
          examined += 1
          reviewer = lead.assigned_reviewer
          reviewer_membership = reviewer.lead_intelligence_memberships.find_by(business:membership.business)
          next unless reviewer.active_for_authentication? && reviewer_membership
          channels = []
          channels << 'email' if LeadIntelligence::Alerts.configured?(lead.business, 'email') && reviewer.email.present?
          snapshot = LeadIntelligence::CompanyTelegram.snapshot(membership.business, 'follow_up', reviewer_id: reviewer.id)
          channels << 'telegram' if snapshot
          (channels - reviewer_membership.muted_channels).each do |channel|
            delivery = lead.with_lock do
              next unless lead.next_follow_up_at == due && !terminal.include?(lead.status)
              record = LeadIntelligence::Reminder.find_or_initialize_by(lead: lead, due_at: due, channel: channel)
              if record.new_record?
                record.update!(state: 'claimed')
              elsif channel == 'email' && record.state == 'retry_pending' && record.updated_at <= 5.minutes.ago
                record.update!(state: 'retry_claimed')
              else
                next
              end
              record
            end
            next unless delivery
            begin
              if channel == 'email'
                LeadIntelligenceMailer.follow_up(lead.id, reviewer.id).deliver_now
              else
                delivered = LeadIntelligence::CompanyTelegram.deliver(lead: lead, event: 'follow_up', snapshot: snapshot, due_at: due)
                unless delivered
                  delivery.update!(state: 'denied')
                  next
                end
              end
            rescue Errno::ECONNREFUSED, Net::OpenTimeout, SocketError => exception
              state = delivery.state == 'claimed' ? 'retry_pending' : 'failed'
              delivery.update!(state: state, error_class: exception.class.name)
              error("Follow-up #{delivery.id} #{channel} #{state} (#{exception.class})")
              next
            rescue *LeadIntelligence::Alerts::REJECTIONS => exception
              delivery.update!(state: 'failed', error_class: exception.class.name)
              error("Follow-up #{delivery.id} #{channel} rejected (#{exception.class})")
              next
            rescue StandardError => exception
              delivery.update!(state: 'unconfirmed', error_class: exception.class.name)
              error("Follow-up #{delivery.id} #{channel} delivery unconfirmed (#{exception.class})")
              next
            end
            delivery.update!(state: 'sent')
          end
        end
      end
      memory['last_sweep'] = Time.current.iso8601
      memory['due_examined'] = examined
    end
  end
end
