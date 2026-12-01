module LeadIntelligence
  class Discovery
    def self.ingest(user:, source:, payload:, providers: [], business: nil, filters: nil, facebook: nil)
      conversation = Conversation.new(payload)
      return :filtered if filters && !filters.accepts?(conversation)
      leads = user.lead_intelligence_leads
      fingerprints = [conversation.fingerprint, *conversation.legacy_fingerprints]
      duplicate = lambda do
        leads.exists?(fingerprint: fingerprints) ||
          (facebook && leads.where("analysis_details -> 'facebook' ->> 'object_id' = ?", facebook.fetch('object_id')).exists?)
      end
      return :duplicate if duplicate.call

      businesses = user.lead_intelligence_businesses.where(active: true).pluck(:key)
      businesses &= [business] if business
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
      lead = user.with_lock do
        next if duplicate.call

        leads.create!(analysis.merge(
          source: source.to_s.first(100),
          source_url: conversation.url,
          fingerprint: conversation.fingerprint,
          title: conversation.title,
          content: conversation.content,
          author: conversation.author,
          location: conversation.location || analysis.dig(:analysis_details, "location"),
          source_published_at: conversation.published_at,
          priority: priority
        ))
      end
      return :duplicate unless lead

      Processor.notify!(lead)
      local = ProviderAnalysis.local_providers(providers)
      if local.any?
        enriched = ProviderAnalysis.call(conversation, classification, local)
        lead.with_lock do
          changes = enriched.slice(:analysis_details, :ai_explanation)
          changes[:response_draft] = enriched[:response_draft] if lead.response_draft == analysis[:response_draft] && lead.approved_draft.blank? && lead.conversation_entries.empty?
          changes[:analysis_details]['facebook'] = facebook if facebook
          lead.update!(changes)
        end
      end
      :created
    end
  end
end
