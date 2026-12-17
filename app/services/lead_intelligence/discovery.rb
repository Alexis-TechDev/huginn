module LeadIntelligence
  class Discovery
    def self.capture_policy(user:, business:)
      return unless User.find_by(id: user.id)&.active_for_authentication?

      membership = WorkspaceLeads.membership(user, business)
      [membership, GeographicAssessment.capture(membership.business)] if membership&.can_manage_sources?
    end

    def self.ingest(user:, source:, payload:, business: nil, filters: nil, facebook: nil,
                    feed: nil, agent: nil, upstream: nil, scan_policy: nil)
      return :irrelevant unless User.find_by(id: user.id)&.active_for_authentication?

      conversation = Conversation.new(payload)
      return :filtered if filters && !filters.accepts?(conversation)
      allowed = Business.where(active: true, key: business || Lead::BUSINESSES)
      memberships = user.lead_intelligence_memberships.where(business: allowed).includes(:business).index_by { |membership| membership.business.key }
      if scan_policy
        initial, = scan_policy
        return :irrelevant unless initial.business.key == business && initial.user_id == user.id

        current = memberships[initial.business.key]
        return :irrelevant unless current&.id == initial.id && current.updated_at == initial.updated_at &&
          current.business.updated_at == initial.business.updated_at
      end
      businesses = memberships.keys
      return :irrelevant if businesses.empty?
      policies = scan_policy ? {business => scan_policy.last} :
        memberships.transform_values { |membership| GeographicAssessment.capture(membership.business) }

      classification = if filters
                         Classifier.call(conversation, businesses: businesses, filters: filters)
                       else
                         Classifier.call(conversation, businesses: businesses)
                       end
      return :irrelevant unless classification

      key = classification.fetch(:business)
      return :irrelevant unless memberships.key?(key) && (!business || key == business)

      expected = memberships.fetch(key)
      policy = policies.fetch(key)
      geo = GeographicAssessment.new.call(conversation, classification, policy)
      return :irrelevant unless geo.accepted?

      leads = user.lead_intelligence_leads.where(business: key)
      fingerprints = conversation.fingerprints_for(key)
      source_authorized = lambda do
        geo.accepted? && geo.revision == policy.revision &&
          authorized?(user, expected, feed: feed, agent: agent, upstream: upstream) &&
          GeographicAssessment.current?(expected.business, policy)
      end

      analysis = ProviderAnalysis.call(conversation, classification, [])
      priority = Processor.priority_for(analysis.fetch(:score))
      return :irrelevant if priority == 'irrelevant'

      analysis[:analysis_details]['facebook'] = facebook if facebook
      lead = Lead.transaction do
        next :irrelevant unless source_authorized.call
        next if leads.exists?(fingerprint: fingerprints) ||
          (facebook && leads.where("analysis_details -> 'facebook' ->> 'object_id' = ?", facebook.fetch('object_id')).exists?)

        created = leads.create!(analysis.merge(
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
        GeographicDecision.record!(created, geo, origin: 'discovery')
        created
      end
      return :irrelevant if lead == :irrelevant
      return :duplicate unless lead

      # Notification delivery updates these fields before optional enrichment.
      notification_fields = %w[updated_at alert_status notified_at]
      enrichment_snapshot = lead.attributes.except(*notification_fields)
      Processor.notify!(lead)
      enriched = enrich(user, key, conversation, classification) if Lead.transaction { source_authorized.call }
      if enriched
        Lead.transaction do
          next unless source_authorized.call
          current = Lead.lock.find_by(id: lead.id)
          next unless current && current.attributes.except(*notification_fields) == enrichment_snapshot

          changes = enriched.slice(:analysis_details, :ai_explanation)
          if current.approved_draft.blank? && current.conversation_entries.empty? &&
              !current.outreach_state.values_at('human_controlled', 'stopped').any?
            changes[:response_draft] = enriched[:response_draft]
          end
          changes[:analysis_details]['facebook'] = facebook if facebook
          current.update!(changes.merge(updated_at: current.next_crm_timestamp))
        end
      end
      :created
    rescue GeographicLookup::Unavailable
      :irrelevant
    end

    def self.enrich(user, key, conversation, classification)
      AiManagement.new(actor: user, business: key).analyze!(conversation, classification)
    rescue ProviderAnalysis::Unavailable
      nil
    end
    private_class_method :enrich

    def self.authorized?(user, expected, feed:, agent:, upstream:)
      key = expected.business.key
      membership = WorkspaceLeads.membership(user, key, lock: true)
      return false unless membership&.id == expected.id && membership.updated_at == expected.updated_at &&
        membership.business.reload.updated_at == expected.business.updated_at &&
        User.lock.find_by(id: user.id)&.active_for_authentication?

      return false if (feed && agent) || (upstream && !agent)

      if feed
        membership.can_manage_sources? && Source.lock.find_by(id: feed.id, user_id: user.id, business: key,
          enabled: true, feed_url: feed.feed_url, name: feed.name).present?
      elsif agent
        return false unless membership.can_manage_sources?

        ids = [agent.id, upstream&.id].compact
        records = Agent.where(id: ids, user_id: user.id, disabled: false, deactivated: false).order(:id).lock.index_by(&:id)
        receiver = records[agent.id]
        receiver && receiver.options == agent.options &&
          (receiver.options['business'].blank? || receiver.options['business'] == key) &&
          (upstream.nil? || (records.key?(upstream.id) && Link.lock.find_by(source_id: upstream.id, receiver_id: agent.id)))
      else
        true
      end
    end
    private_class_method :authorized?
  end
end
