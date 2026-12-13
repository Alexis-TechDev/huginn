module Agents
  class LeadDiscoveryAgent < Agent
    cannot_be_scheduled!
    cannot_create_events!

    description <<~MD
      Save prospective customer requests to the owner's Lead Intelligence CRM.
      Link an RSS Agent or a Website Agent configured to emit `url`, `title` and `content`.
      Optional fields include `description`, `author`, `authors`, and `date_published`.
      Only use sources for which collection is permitted.

      Set `provider_agent_ids` to your OpenAI LLM Agent IDs in primary-to-fallback
      order, or leave it empty to use local rules. Provider agents can be disabled
      and are called directly with a CRM prompt. Lead replies are stored as drafts.

      Set `business` to the company's workspace key for company-specific discovery.
      `intent_filters` accepts keyword, language, location, and original-host
      lists. See the Lead Intelligence setup guide. Use separate receivers for
      sources requiring different filters or business scope.
    MD

    def default_options
      { 'provider_agent_ids' => [], 'intent_filters' => {} }
    end

    def validate_options
      ids = options['provider_agent_ids']
      unless ids.is_a?(Array) && ids.size <= 2 && ids.all? { |id| id.to_s.match?(/\A[1-9]\d{0,18}\z/) } &&
          providers.size == ids.size
        errors.add(:base, 'Select up to two distinct OpenAI LLM agents that you own')
      end
      if options['business'].present? && !LeadIntelligence::Lead::BUSINESSES.include?(options['business']) &&
          !user&.lead_intelligence_businesses&.exists?(active: true, key: options['business'])
        errors.add(:base, 'Select an active company you belong to')
      end
      unless LeadIntelligence::IntentFilters.valid?(options.fetch('intent_filters', {}))
        errors.add(:base, 'Intent filters must use supported list options and a prefer or require location mode')
      end
    end

    def working?
      !recent_error_logs?
    end

    def receive(incoming_events)
      configured_providers = providers
      filters = LeadIntelligence::IntentFilters.new(options.fetch('intent_filters', {}))
      counts = Hash.new(0)
      incoming_events.each do |event|
        next unless event.agent.user_id == user_id

        begin
          status = LeadIntelligence::Discovery.ingest(
            user: user, source: event.agent.name, payload: event.payload, providers: configured_providers,
            business: options['business'].presence, filters: filters
          )
          counts[status] += 1
          if status == :irrelevant
            conversation = LeadIntelligence::Conversation.new(event.payload)
            scope = user.lead_intelligence_businesses.where(active: true).pluck(:key)
            scope &= [options['business']] if options['business'].present?
            direction = LeadIntelligence::Classifier.direction(conversation, businesses: scope, filters: filters)
            counts["irrelevant_#{direction}"] += 1
          end
        rescue LeadIntelligence::Conversation::Invalid => exception
          counts[:invalid] += 1
          log "Skipped event ##{event.id}: #{exception.message}"
        end
      end
      log "Lead discovery: #{counts.map { |status, count| "#{status}=#{count}" }.join(', ')}" if counts.any?
    end


    def self.providers_for(user, business)
      receivers = user.agents.where(type: sti_name).order(:id).to_a
      receiver = receivers.find { |agent| agent.options['business'] == business } ||
        (receivers.find { |agent| agent.options['business'].blank? } if LeadIntelligence::Lead::BUSINESSES.include?(business))
      receiver ? receiver.providers : []
    end

    def providers
      return [] unless user

      ids = Array(options['provider_agent_ids']).map(&:to_s).uniq
      agents = user.agents.where(type: 'Agents::OpenaiLlmAgent', id: ids).index_by { |agent| agent.id.to_s }
      ids.filter_map { |id| agents[id] }
    end
  end
end
