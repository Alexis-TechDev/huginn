module LeadIntelligence
  class Discovery
    def self.ingest(user:, source:, payload:, providers: [], business: nil, filters: nil, facebook: nil)
      conversation = Conversation.new(payload)
      return :filtered if filters && !filters.accepts?(conversation)
      businesses = user.lead_intelligence_businesses.where(active: true).pluck(:key)
      businesses &= business ? [business] : Lead::BUSINESSES
      return :irrelevant if businesses.empty?

      leads = user.lead_intelligence_leads
      fingerprints = conversation.fingerprints_for(business)
      candidates = business.to_s.start_with?('client_') ? leads.where(business: business) : leads.where(business: Lead::BUSINESSES)
      duplicate = lambda do
        candidates.exists?(fingerprint: fingerprints) ||
          (facebook && candidates.where("analysis_details -> 'facebook' ->> 'object_id' = ?", facebook.fetch('object_id')).exists?)
      end
      return :duplicate if duplicate.call

      classification = if filters
                         Classifier.call(conversation, businesses: businesses, filters: filters)
                       else
                         Classifier.call(conversation, businesses: businesses)
                       end
      return :irrelevant unless classification

      analysis = ProviderAnalysis.call(conversation, classification, [])
      priority = Processor.priority_for(analysis.fetch(:score))
      return :irrelevant if priority == 'irrelevant'

      analysis[:analysis_details]['facebook'] = facebook if facebook
      lead = Lead.transaction do
        if business.to_s.start_with?('client_') && !WorkspaceLeads.membership(user, business, lock: true)
          next :irrelevant
        end
        user.lock!
        next if duplicate.call

        leads.create!(analysis.merge(
          source: source.to_s.first(100),
          source_url: conversation.url,
          fingerprint: fingerprints.first,
          title: conversation.title,
          content: conversation.content,
          author: conversation.author,
          location: conversation.location,
          source_published_at: conversation.published_at,
          priority: priority
        ))
      end
      return :irrelevant if lead == :irrelevant
      return :duplicate unless lead

      # Notification delivery updates these fields before optional enrichment.
      notification_fields = %w[updated_at alert_status notified_at]
      enrichment_snapshot = lead.attributes.except(*notification_fields)
      Processor.notify!(lead)
      local = ProviderAnalysis.local_providers(providers)
      if local.any?
        enriched = ProviderAnalysis.call(conversation, classification, local)
        lead.with_lock do
          next unless lead.attributes.except(*notification_fields) == enrichment_snapshot

          changes = enriched.slice(:analysis_details, :ai_explanation)
          if lead.approved_draft.blank? && lead.conversation_entries.empty? &&
              !lead.outreach_state.values_at('human_controlled', 'stopped').any?
            changes[:response_draft] = enriched[:response_draft]
          end
          changes[:analysis_details]['facebook'] = facebook if facebook
          lead.update!(changes.merge(updated_at: lead.next_crm_timestamp))
        end
      end
      :created
    end
  end
end
