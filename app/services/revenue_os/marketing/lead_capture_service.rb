module RevenueOS
  module Marketing
    class LeadCaptureService
      class InvalidStateError < StandardError; end

      def self.capture!(actor:, account:, business:, funnel:, prospect_name:, message:, prospect_company: nil, prospect_email: nil, location_text: nil, ip_address: nil)
        clean_name = prospect_name.to_s.strip
        clean_message = message.to_s.strip
        raise ArgumentError, 'prospect_name is required' if clean_name.empty?
        raise ArgumentError, 'message is required' if clean_message.empty?

        ActiveRecord::Base.transaction do
          locked_funnel = RevenueOS::Marketing::Funnel.lock('FOR UPDATE').find(funnel.id)
          unless locked_funnel.customer_account_id == account.id && locked_funnel.business_id == business.id
            raise InvalidStateError, 'Funnel does not belong to this workspace'
          end
          unless locked_funnel.status == 'published'
            raise InvalidStateError, "Funnel '#{locked_funnel.slug}' is not published (current status: #{locked_funnel.status})"
          end

          scored = RevenueOS::Discovery::LeadScorer.score(
            account: account,
            business: business,
            signal_text: clean_message,
            location_text: location_text,
            prospect_name: clean_name,
            prospect_company: prospect_company
          )

          opportunity = RevenueOS::Discovery::Opportunity.create!(
            customer_account: account,
            business: business,
            created_by_user: actor,
            source_channel: 'inbound_form',
            title: "#{locked_funnel.name}: #{clean_name}".truncate(200),
            prospect_name: clean_name,
            prospect_company: prospect_company.presence&.to_s,
            location_text: location_text.presence&.to_s,
            signal_text: clean_message,
            score_total: scored[:score_total],
            score_breakdown: scored[:score_breakdown],
            status: 'new'
          )

          submission = RevenueOS::Marketing::InboundSubmission.create!(
            customer_account: account,
            business: business,
            funnel: locked_funnel,
            opportunity: opportunity,
            prospect_name: clean_name,
            prospect_company: prospect_company.presence&.to_s,
            prospect_email: prospect_email.presence&.to_s&.downcase&.strip,
            location_text: location_text.presence&.to_s,
            message: clean_message,
            created_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'marketing.inbound_captured',
            actor: actor,
            account: account,
            business: business,
            target: submission,
            metadata: {
              funnel_id: locked_funnel.id,
              funnel_slug: locked_funnel.slug,
              opportunity_id: opportunity.id,
              score_total: opportunity.score_total
            },
            ip_address: ip_address
          )

          { submission: submission, opportunity: opportunity }
        end
      end
    end
  end
end
