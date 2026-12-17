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
    PROPERTY_INTENT = /\b(?:land|property|real estate|properties|plot)\b/i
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
      GeographicPolicy.uncached { capture(business) == snapshot }
    end

    def initialize(lookup: GeographicLookup.new, interpreter: GeographicInterpretation.new, now: Time.current)
      @lookup, @interpreter, @now = lookup, interpreter, now
    end

    def call(conversation, classification, snapshot, corrections: [], correction: nil, previous_evidence: nil)
      @revision = snapshot.revision
      @source_url = conversation.url
      @published_at = conversation.published_at
      @corrections, @reviewer_event = [], nil
      interpretation = @interpreter.call(conversation)
      claims = GeographicCoverage.verify(conversation, interpretation)
      evidence = claims ? source_evidence(conversation, claims, previous_evidence) : []
      if classification.nil?
        return result('review', nil, nil, evidence, reason: 'Commercial buyer intent needs review.')
      end
      unless claims && evidence.none? { |item| item['dimension'] == 'unresolved_location' }
        return result('review', nil, nil, evidence, reason: 'The geographic evidence is incomplete or contains an unassigned location.')
      end

      property = classification[:intent].to_s.match?(PROPERTY_INTENT)
      dimensions = property ? PROPERTY_DIMENSIONS : SERVICE_DIMENSIONS
      if dimensions == SERVICE_DIMENSIONS && evidence.any? { |item| unrelated_service?(item, classification[:intent]) }
        return result('review', nil, nil, evidence, reason: 'A location cannot be tied to the requested service.')
      end
      valid_dimensions = evidence.select { |item| correctable?(item, dimensions) }.pluck('dimension')
      @reviewer_event = correction if correction && valid_dimensions.include?(correction['dimension'])
      @corrections = (corrections + [@reviewer_event].compact).index_by { |item| item['dimension'] }.values.select do |item|
        valid_dimensions.include?(item['dimension']) && item['source_url'] == @source_url
      end
      remote_claims = interpretation.claims.select { |claim| claim.dimension == 'remote_service' }
      remote = remote_claims.any? { |claim| claim.stance == 'affirmative' }
      remote_required = remote_claims.any?(&:required)
      remote_conflict = remote && remote_claims.any? { |claim| claim.stance == 'negative' }
      evaluate(snapshot, dimensions, evidence, remote, remote_required, remote_conflict)
    rescue GeographicLookup::Unavailable
      result('review', nil, nil, [])
    end

    def reviewer_correction(dimension:, place:, source_url:, revision:, lead_version:, reason:, supersedes: nil)
      {'dimension' => dimension, 'place' => place, 'provenance' => 'reviewer',
       'verification' => 'reviewer_interpretation', 'reason' => reason, 'source_url' => source_url,
       'observed_at' => @now.iso8601(6), 'policy_revision' => revision, 'lead_version' => lead_version,
       'supersedes_decision_id' => supersedes}.compact
    end

    private

    # A second, unrelated request in the same post cannot locate the first.
    def unrelated_service?(item, intent)
      return false unless intent.present? && item['dimension'] == 'service_location' && item['place']

      context = item.fetch('context')
      return false if context.match?(/\A(?:service|project|work|installation)\b/i)

      pattern = Classifier::SERVICES.dig(intent, 1) || /\b#{Regexp.escape(intent)}\b/i
      !context.match?(pattern)
    end

    def correctable?(item, dimensions)
      (dimensions.include?(item['dimension']) || (dimensions == SERVICE_DIMENSIONS && item['dimension'] == 'post_location')) &&
        %w[affirmative unsupported metadata].include?(item['stance'])
    end

    def source_evidence(conversation, claims, previous_evidence)
      evidence = claims.map do |claim|
        place = @lookup.recognize(claim.candidate) if claim.candidate && claim.stance == 'affirmative' && claim.dimension != 'reference_location'
        explicit = claim.stance == 'affirmative' && (place || claim.dimension == 'remote_service')
        fact(claim.dimension, claim.candidate || claim.context, claim.context, 'source_statement',
          explicit ? 'explicit_claim' : 'unknown', claim.stance, place).merge(
            'field' => claim.field, 'offset' => claim.offset + (claim.candidate ? claim.context.rindex(claim.candidate).to_i : 0))
      end
      if conversation.location.present?
        place = @lookup.recognize(conversation.location)
        evidence << fact('post_location', conversation.location, conversation.location, 'source_metadata',
          place ? 'inferred_metadata' : 'unknown', 'metadata', place).merge('field' => 'location', 'offset' => 0)
      end
      prior = previous_evidence&.group_by { |item| evidence_identity(item) }
      evidence.uniq.map do |item|
        matches = prior&.fetch(evidence_identity(item), []) || []
        original = matches.find { |old| old.values_at('field', 'offset', 'stance') == item.values_at('field', 'offset', 'stance') }
        original ||= matches.find { |old| !old.key?('field') && old['stance'] == item['stance'] }
        item.merge('observed_at' => previous_evidence.nil? ? @now.iso8601(6) : original&.fetch('observed_at', nil))
      end
    end

    def evidence_identity(item)
      item.values_at('source_url', 'dimension', 'provenance', 'excerpt')
    end

    def fact(dimension, excerpt, context, provenance, status, stance, place)
      {'dimension' => dimension, 'place' => place, 'excerpt' => excerpt, 'context' => context,
       'stance' => stance, 'provenance' => provenance, 'verification' => status,
       'resolution' => place && 'catalogue_match', 'confidence' => status,
       'source_url' => @source_url, 'source_published_at' => @published_at&.iso8601(6),
       'policy_revision' => @revision}
    end

    def evaluate(snapshot, dimensions, evidence, remote, remote_required, remote_conflict)
      settings = snapshot.settings
      targets = settings.fetch('targets')
      exclusions = targets.select { |target| target['priority'] == 'excluded' }
      current_evidence = evidence.reject { |item| GeographicCoverage::NON_COMMERCIAL.include?(item['stance']) }
      applicable = current_evidence.select { |item| dimensions.include?(item['dimension']) }
      if applicable.empty? && dimensions == SERVICE_DIMENSIONS
        applicable = current_evidence.select { |item| item['dimension'] == 'post_location' }
      end
      applied = @corrections.select { |item| applicable.any? { |fact| fact['dimension'] == item['dimension'] } }
      corrected_dimensions = applied.pluck('dimension')
      effective = applicable.reject { |item| corrected_dimensions.include?(item['dimension']) } + applied

      # Preserve both original and reviewer interpretations for exclusion checks.
      excluded = (applicable + effective).select { |item| item['place'] }.product(exclusions)
        .find { |item, target| match_rule(item['place'], target) == true }
      return result('excluded', *excluded, evidence) if excluded

      original_groups = applicable.group_by { |item| item['dimension'] }
      groups = effective.group_by { |item| item['dimension'] }
      conflict = conflicting_group(original_groups, dimensions) || conflicting_group(groups, dimensions)
      if conflict
        marked = evidence.map { |item| conflict.include?(item) ? item.merge('verification' => 'conflicting', 'confidence' => 'conflicting') : item }
        return result('conflicting', conflict.first, nil, marked, reason: 'The source gives incompatible locations for the request.')
      end
      if exclusions.any? && (original_groups.empty? || original_groups.values.any? { |items| exclusion_uncertain?(items, exclusions) } ||
          groups.values.any? { |items| exclusion_uncertain?(items, exclusions) })
        return result('review', nil, nil, evidence, reason: 'An exclusion cannot be ruled out with the available geographic evidence.')
      end
      if remote_conflict && dimensions == SERVICE_DIMENSIONS
        return result('conflicting', nil, nil, evidence, reason: 'The source gives incompatible delivery requirements.')
      end

      if groups.values.flatten.any? { |item| item['place'].nil? }
        return result('review', nil, nil, evidence) if remote && dimensions == SERVICE_DIMENSIONS
        return result('unknown', nil, nil, evidence)
      end
      relevant = (dimensions + ['post_location']).filter_map { |dimension| groups[dimension] }.first || []
      selected = strongest(relevant)

      inclusions = targets - exclusions
      status, market = market_match(selected, settings, inclusions, snapshot.default_international)
      if dimensions == PROPERTY_DIMENSIONS && %w[primary secondary].include?(status)
        # A broad purchase area must not hide a more specific property location.
        property = strongest(groups.fetch('property_location', []))
        if property && property != selected
          property_status, property_market = market_match(property, settings, inclusions, snapshot.default_international)
          return result(property_status, property, property_market, evidence) unless %w[primary secondary].include?(property_status)
        end
      end
      if dimensions == SERVICE_DIMENSIONS
        # A mandatory destination is a constraint even for optional remote work.
        (original_groups.values_at(*RECEIVING_DIMENSIONS) + groups.values_at(*RECEIVING_DIMENSIONS)).compact.uniq.each do |items|
          destination = strongest(items)
          destination_status, destination_market = market_match(destination, settings, inclusions, snapshot.default_international)
          unless %w[primary secondary].include?(destination_status)
            return result(destination_status, destination, destination_market, evidence)
          end
        end
      end
      if remote && dimensions == SERVICE_DIMENSIONS
        remote_status = remote_match(settings, groups, status)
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

    def remote_match(settings, groups, market_status)
      scope = GeographicPolicy.remote_scope(settings)
      return 'outside' if scope == 'disabled'
      return 'review' unless GeographicPolicy::REMOTE_SCOPES.include?(scope)

      usable_locations = groups.values_at(*SERVICE_DIMENSIONS).compact.flatten
      return 'review' if usable_locations.any? { |item| item['place'].nil? }

      return market_status == 'outside' ? 'outside' : 'review' if scope == 'markets' &&
        !%w[primary secondary].include?(market_status)

      if scope == 'countries'
        countries = settings.fetch('remote_countries', [])
        return 'review' unless countries.is_a?(Array) && countries.any? &&
          countries.all? { |id| @lookup.find(id)&.fetch('kind') == 'country' }

        return 'review' if usable_locations.empty?
        within_countries = usable_locations.all? do |item|
          place = item.fetch('place')
          ([place['id'], *place['parents']] & countries).any?
        end
        return 'outside' unless within_countries
      end
      'remote'
    end

    def conflicting_group(groups, dimensions)
      candidates = groups.values
      # Both property dimensions describe the same prospective transaction.
      candidates += [groups.values_at(*PROPERTY_DIMENSIONS).compact.flatten] if dimensions == PROPERTY_DIMENSIONS
      candidates.find { |items| conflict?(items.select { |item| item['place'] }) }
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
        'assessed_at' => @now.iso8601(6), 'reviewer_interpretations' => @corrections,
        'reviewer_correction' => @reviewer_event
      })
    end
  end
end
