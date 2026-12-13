module LeadIntelligence
  class GeographicAssessment
    Snapshot = Struct.new(:revision, :settings, :default_international, keyword_init: true)
    Result = Struct.new(:revision, :decision, :evidence, keyword_init: true) do
      def accepted?
        %w[primary secondary remote].include?(decision['status'])
      end
    end

    DIMENSIONS = %w[residence business_location post_location service_location property_location purchase_destination delivery_location].freeze
    PROPERTY_DIMENSIONS = %w[purchase_destination property_location].freeze
    SERVICE_DIMENSIONS = %w[service_location delivery_location business_location residence].freeze
    RECEIVING_DIMENSIONS = %w[service_location delivery_location].freeze
    STATEMENTS = {
      'residence' => /\b(?:i|we) (?:live|reside|am based|are based) in (.{1,130})/i,
      'business_location' => /\b(?:our|my|the) (?:company|business|office) (?:is )?(?:based |located )?in (.{1,130})/i,
      'post_location' => /\b(?:post location|posted from)\s*[: ]\s*(.{1,130})/i,
      'purchase_destination' => /\b(?:buy|purchase|acquire|invest in|want|need|seeking|looking for|considering)\b.{0,80}?\b(?:land|plots?|propert(?:y|ies)|house|home|apartment|real estate)\b.{0,25}?\b(?:in|at)\s+(.{1,130})/i,
      'property_location' => /\b(?:land|plots?|property|house|apartment) (?:is )?(?:located |situated )?(?:in|at) (.{1,130})/i,
      'delivery_location' => /\b(?:deliver(?:y|ed)?|ship(?:ped|ping)?) (?:to|in) (.{1,130})/i,
      'service_location' => /\b(?:need|want|looking for|seeking|website|web developer|software|developer|application|app|training|services?|installation|on[- ]site)\b.{0,65}?\b(?:in|at) (.{1,130})/i
    }.freeze
    PROPERTY_INTENT = /\b(?:land|property|real estate|properties|plot)\b/i
    REMOTE = /\b(?:fully remote|remote (?:work|developer|development|position|service)|(?:can|may) work remotely|work from anywhere|open to remote|remote (?:is )?(?:fine|okay|accepted)|(?:remote|online) training)\b/i
    REMOTE_REQUIRED = /\b(?:fully remote|remote[- ]only|remote (?:only|required)|must (?:be remote|work remotely))\b/i
    IN_PERSON = /\b(?:on[- ]site|in[- ]person|(?:not|no) (?:fully )?remote|remote (?:is )?(?:not (?:permitted|allowed|accepted|an option)|unavailable)|(?:cannot|can't|can’t) work remotely)\b/i
    RADIUS_UNSUPPORTED = :unresolved
    REASONS = {
      'primary' => 'Evidence supports a primary market.',
      'secondary' => 'Evidence supports an approved secondary market or broader coverage.',
      'remote' => 'The request explicitly permits remote service.',
      'excluded' => 'Evidence matches an excluded area.',
      'outside' => 'The relevant location is outside approved markets.',
      'unknown' => 'The required geographic evidence is insufficient.',
      'conflicting' => 'The source gives incompatible locations for the relevant geographic dimension.',
      'review' => 'A location or geographic rule needs human review.'
    }.freeze

    def self.capture(business)
      policy = GeographicPolicy.find_by(business: business)
      return Snapshot.new(revision: policy.revision, settings: policy.settings, default_international: false) if policy

      catalogue = GeographicLookup.new(provider: GeographicLookup::Catalogue.new)
      Snapshot.new(revision: 0, settings: GeographicPolicy.default_for(business.key, lookup: catalogue),
        default_international: business.key == 'devforge')
    end

    # All policy writers and callers of this check hold the Business row first.
    def self.current?(business, snapshot)
      GeographicPolicy.uncached { GeographicPolicy.where(business: business).pick(:revision).to_i == snapshot.revision }
    end

    def initialize(lookup: GeographicLookup.new, now: Time.current)
      @lookup, @now = lookup, now
    end

    def call(conversation, classification, snapshot, correction: nil)
      @revision = snapshot.revision
      @source_url = conversation.url
      @correction = nil
      text = [conversation.title, conversation.content].uniq.join(". ")
      evidence, limited = extract(text, conversation.location)
      if correction && evidence.any? { |item| item['dimension'] == correction['dimension'] }
        @correction = correction
      end
      required_remote = text.gsub(IN_PERSON, ' ')[REMOTE_REQUIRED]
      remote_claim = (required_remote || text[REMOTE]) unless text.match?(IN_PERSON)
      evidence << fact('remote_service', remote_claim, 'source_statement', 'explicit_claim') if remote_claim
      if classification.nil?
        return result('review', nil, nil, evidence, reason: 'Commercial buyer intent needs review.')
      end
      return result('review', nil, nil, evidence, reason: 'The source exceeds the geographic evidence limit.') if limited
      if required_remote && !remote_claim
        return result('conflicting', nil, nil, evidence, reason: 'The source gives incompatible delivery requirements.')
      end

      property = classification[:business] == 'properties' || classification[:intent].to_s.match?(PROPERTY_INTENT)
      dimensions = property ? PROPERTY_DIMENSIONS : SERVICE_DIMENSIONS
      evaluate(snapshot, dimensions, evidence, remote_claim.present?, required_remote.present?)
    rescue GeographicLookup::Unavailable
      result('review', nil, nil, [])
    end

    def reviewer_correction(dimension:, place:, source_url:, revision:, lead_version:, reason:)
      @source_url, @revision = source_url, revision
      fact(dimension, reason, 'reviewer', 'reviewer_interpretation', place).merge(
        'reason' => reason, 'lead_version' => lead_version)
    end

    private

    def extract(text, location)
      clauses = text.split(/[.!?;]+|\s+(?:but|and)\s+(?=(?:i|we|my|our|want|need)\b)/i)
      limited = clauses.length > 150
      items = STATEMENTS.flat_map do |dimension, pattern|
        matches = clauses.first(150).filter_map { |clause| clause.match(pattern) }
        limited ||= matches.length > 4
        matches.first(4).flat_map do |match|
          # Explicit alternatives remain separate evidence instead of choosing the first.
          match[1].split(/\s+(?:or|and)\s+(?:in\s+)?/i, 3).map do |candidate|
            if candidate.match?(/\A(?:not|outside|anywhere except)\b/i) || match.pre_match.match?(/\b(?:don't|do not|never|not|formerly|previously|used to)\b/i)
              fact(dimension, candidate, 'source_statement', 'unknown')
            else
              place = @lookup.recognize(candidate.strip)
              fact(dimension, candidate, 'source_statement', place ? 'explicit_claim' : 'unknown', place)
            end
          end
        end
      end
      if location.present?
        place = @lookup.recognize(location)
        items << fact('post_location', location, 'source_metadata', place ? 'inferred_metadata' : 'unknown', place)
      end
      [items.uniq { |item| item.values_at('dimension', 'place', 'excerpt', 'provenance') }, limited]
    end

    def fact(dimension, excerpt, provenance, status, place = nil)
      {'dimension' => dimension, 'place' => place, 'excerpt' => excerpt.to_s.strip.first(160),
       'provenance' => provenance, 'verification' => status,
       'resolution' => place && 'catalogue_match',
       'confidence' => status,
       'source_url' => @source_url, 'observed_at' => @now.iso8601, 'policy_revision' => @revision}
    end

    def evaluate(snapshot, dimensions, evidence, remote, remote_required)
      settings = snapshot.settings
      targets = settings.fetch('targets')
      exclusions = targets.select { |target| target['priority'] == 'excluded' }
      applicable = evidence.select { |item| dimensions.include?(item['dimension']) }
      applicable = evidence.select { |item| item['dimension'] == 'post_location' } if applicable.empty? && dimensions == SERVICE_DIMENSIONS
      effective = if @correction && applicable.any? { |item| item['dimension'] == @correction['dimension'] }
                    applicable.reject { |item| item['dimension'] == @correction['dimension'] } + [@correction]
                  else
                    applicable
                  end
      # A reviewer may refine targeting but cannot dismiss a source exclusion.
      excluded = (applicable + effective).select { |item| item['place'] }.product(exclusions)
        .find { |item, target| match_rule(item['place'], target) == true }
      return result('excluded', *excluded, evidence) if excluded

      groups = effective.group_by { |item| item['dimension'] }
      conflicting = groups.values.find { |items| conflict?(items.select { |item| item['place'] }) }
      if conflicting
        marked = evidence.map { |item| conflicting.include?(item) ? item.merge('verification' => 'conflicting') : item }
        return result('conflicting', conflicting.first, nil, marked)
      end

      original_groups = applicable.group_by { |item| item['dimension'] }
      if exclusions.any? && (original_groups.empty? || original_groups.values.any? { |items| exclusion_uncertain?(items, exclusions) } ||
          groups.values.any? { |items| exclusion_uncertain?(items, exclusions) })
        return result('review', nil, nil, evidence, reason: 'An exclusion cannot be ruled out with the available geographic evidence.')
      end

      relevant = (dimensions + ['post_location']).filter_map { |dimension| groups[dimension] }.first || []
      selected = strongest(relevant)
      if relevant.any? { |item| item['place'].nil? }
        return result('unknown', selected, nil, evidence)
      end

      inclusions = targets - exclusions
      status, market = market_match(selected, settings, inclusions, snapshot.default_international)
      if remote && dimensions == SERVICE_DIMENSIONS
        remote_status = remote_match(settings, inclusions, groups, status, snapshot.default_international)
        return result('remote', selected, market, evidence) if remote_status == 'remote'
        if remote_required || settings['coverage'] == 'remote'
          return result(remote_status, selected, nil, evidence, reason: 'The remote delivery scope could not be satisfied.')
        end
      end
      status = 'outside' if settings['coverage'] == 'remote' || remote_required
      result(status, selected, market, evidence)
    end

    def strongest(items)
      items.select { |item| item['place'] }.min_by do |item|
        [item['verification'] == 'inferred_metadata' ? 1 : 0, -item['place']['parents'].length]
      end
    end

    def exclusion_uncertain?(items, exclusions)
      selected = strongest(items)
      return true if !selected || items.any? { |item| item['place'].nil? || item['provenance'] == 'source_metadata' }

      exclusions.any? { |target| match_rule(selected['place'], target) == RADIUS_UNSUPPORTED }
    end

    def market_match(item, settings, inclusions, default_international)
      return ['review'] if inclusions.empty? && settings['coverage'] == 'selected'
      return ['unknown'] unless item && (item['verification'] != 'inferred_metadata' || settings['matching'] == 'flexible')

      place = item.fetch('place')
      matches = inclusions.sort_by { |target| [target['priority'] == 'primary' ? 0 : 1, -target['place']['parents'].length] }
        .map { |target| [match_rule(place, target), target] }
      matched = matches.find { |match, _target| match == true }&.last
      return [matched['priority'], matched] if matched
      return ['review'] if matches.any? { |match, _target| match == RADIUS_UNSUPPORTED }
      return ['secondary'] if settings['coverage'] == 'global' || default_international

      ['outside']
    end

    def remote_match(settings, inclusions, groups, market_status, default_international)
      scope = GeographicPolicy.remote_scope(settings)
      return 'outside' if scope == 'disabled'
      return 'review' unless GeographicPolicy::REMOTE_SCOPES.include?(scope)

      local_destinations = groups.values_at(*RECEIVING_DIMENSIONS).compact
      local_destinations.each do |items|
        return 'review' if items.any? { |item| item['place'].nil? }
        status, = market_match(strongest(items), settings, inclusions, default_international)
        return status == 'outside' ? 'outside' : 'review' unless %w[primary secondary].include?(status)
      end
      return market_status == 'outside' ? 'outside' : 'review' if scope == 'markets' &&
        !%w[primary secondary].include?(market_status)

      if scope == 'countries'
        countries = settings.fetch('remote_countries', [])
        return 'review' unless countries.is_a?(Array) && countries.any? &&
          countries.all? { |id| @lookup.find(id)&.fetch('kind') == 'country' }

        locations = groups.values_at(*SERVICE_DIMENSIONS).compact.flatten
        return 'review' if locations.empty? || locations.any? { |item| item['place'].nil? }
        within_countries = locations.all? do |item|
          place = item.fetch('place')
          ([place['id'], *place['parents']] & countries).any?
        end
        return 'outside' unless within_countries
      end
      'remote'
    end

    def conflict?(items)
      items.combination(2).any? do |left, right|
        a, b = left['place'], right['place']
        a['id'] != b['id'] && !a['parents'].include?(b['id']) && !b['parents'].include?(a['id'])
      end
    end

    def match_rule(place, target)
      wanted = target.fetch('place')
      if wanted['provenance'] == 'manual'
        context = @lookup.recognize(wanted['context'])
        resolved = @lookup.recognize("#{wanted['name']} #{wanted['kind']}, #{wanted['context']}")
        return RADIUS_UNSUPPORTED unless context && resolved && resolved['kind'] == wanted['kind'] &&
          resolved['parents'].include?(context['id'])

        wanted = resolved
      end
      if target['shape'] == 'boundary'
        return true if place['id'] == wanted['id'] || place['parents'].include?(wanted['id'])
        return RADIUS_UNSUPPORTED if wanted['parents'].include?(place['id'])

        return false
      end

      @points ||= @lookup.reference_points.index_by { |item| item['id'] }
      a, b = @points.values_at(place['id'], wanted['id'])
      return RADIUS_UNSUPPORTED unless a && b

      self.class.distance_km(a['point'], b['point']) <= target.fetch('radius_km')
    end

    def self.distance_km(a, b)
      radians = Math::PI / 180
      lat1, lng1 = a.map { |angle| angle * radians }
      lat2, lng2 = b.map { |angle| angle * radians }
      h = Math.sin((lat2 - lat1) / 2)**2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin((lng2 - lng1) / 2)**2
      2 * 6371 * Math.asin(Math.sqrt(h.clamp(0, 1)))
    end

    def result(status, item, target, evidence, reason: REASONS.fetch(status))
      Result.new(revision: @revision, evidence: evidence, decision: {
        'status' => status, 'reason' => reason, 'dimension' => item&.fetch('dimension') || ('remote_service' if status == 'remote'),
        'market' => target&.dig('place', 'label') || item&.dig('place', 'label'),
        'relevance' => {'primary' => 'primary', 'secondary' => 'secondary', 'remote' => 'remote'}.fetch(status, 'unresolved'),
        'reviewer_correction' => @correction
      })
    end
  end
end
