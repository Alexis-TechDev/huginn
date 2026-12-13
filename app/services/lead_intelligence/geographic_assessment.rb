module LeadIntelligence
  class GeographicAssessment
    Snapshot = Struct.new(:revision, :settings, :default_international, keyword_init: true)
    Result = Struct.new(:revision, :decision, :evidence, keyword_init: true) do
      def accepted?
        %w[primary secondary remote].include?(decision['status'])
      end
    end

    DIMENSIONS = %w[residence business_location post_location service_location property_location purchase_destination delivery_location].freeze
    STATEMENTS = {
      'residence' => /\b(?:i|we) (?:live|reside|am based|are based) in (.{1,130})/i,
      'business_location' => /\b(?:our|my|the) (?:company|business|office) (?:is )?(?:based |located )?in (.{1,130})/i,
      'post_location' => /\b(?:post location|posted from)\s*[: ]\s*(.{1,130})/i,
      'purchase_destination' => /\b(?:buy|purchase|acquire|invest in|want|need|seeking|looking for|considering)\b.{0,80}?\b(?:land|plots?|propert(?:y|ies)|house|home|apartment|real estate)\b.{0,25}?\b(?:in|at)\s+(.{1,130})/i,
      'property_location' => /\b(?:land|plots?|property|house|apartment) (?:located |situated )?(?:in|at) (.{1,130})/i,
      'delivery_location' => /\b(?:deliver(?:y|ed)?|ship(?:ped|ping)?) (?:to|in) (.{1,130})/i,
      'service_location' => /\b(?:need|want|looking for|seeking|website|web developer|software|developer|application|app|training|services?|installation|on[- ]site)\b.{0,65}?\b(?:in|at) (.{1,130})/i
    }.freeze
    PROPERTY_INTENT = /\b(?:land|property|real estate|properties|plot)\b/i
    REMOTE = /\b(?:fully remote|remote (?:work|developer|development|position|service)|(?:can|may) work remotely|work from anywhere|open to remote|remote (?:is )?(?:fine|okay|accepted)|(?:remote|online) training)\b/i
    IN_PERSON = /\b(?:on[- ]site|in[- ]person|not remote|no remote|remote (?:not|is not) (?:permitted|allowed|accepted|an option))\b/i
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
      text = [conversation.title, conversation.content].uniq.join(". ")
      evidence = extract(text, conversation.location)
      if correction
        evidence = evidence.map { |item| item['dimension'] == correction['dimension'] ? item.merge('superseded' => true) : item }
        evidence << correction.merge('policy_revision' => @revision)
      end
      remote_claim = text[REMOTE] unless text.match?(IN_PERSON)
      evidence << fact('remote_service', remote_claim, 'source_statement', 'verified') if remote_claim
      if classification.nil?
        return result('review', nil, nil, evidence, reason: 'Commercial buyer intent needs review.')
      end

      dimensions = if classification[:business] == 'properties' || classification[:intent].to_s.match?(PROPERTY_INTENT)
                     %w[purchase_destination property_location]
                   else
                     %w[service_location delivery_location business_location residence post_location]
                   end
      # Two explicit statements about the same request destination may conflict.
      # Residence never overrides a requested property or service location.
      relevant = dimensions.lazy.map do |dimension|
        evidence.select { |item| item['dimension'] == dimension && !item['superseded'] }
      end.find(&:any?) || []
      evaluate(snapshot, relevant, evidence, remote_claim.present?)
    rescue GeographicLookup::Unavailable
      result('review', nil, nil, [])
    end

    def reviewer_fact(dimension, place, source_url, revision)
      @source_url, @revision = source_url, revision
      fact(dimension, 'Reviewer selected a catalogue place', 'reviewer', 'verified', place)
    end

    private

    def extract(text, location)
      clauses = text.split(/[.!?;]+|\s+(?:but|and)\s+(?=(?:i|we|my|our|want|need)\b)/i).first(150)
      items = STATEMENTS.flat_map do |dimension, pattern|
        clauses.filter_map { |clause| clause.match(pattern) }.first(4).flat_map do |match|
          # Explicit alternatives remain separate evidence instead of choosing the first.
          match[1].split(/\s+(?:or|and)\s+(?:in\s+)?/i, 3).map do |candidate|
            if candidate.match?(/\A(?:not|outside|anywhere except)\b/i) || match.pre_match.match?(/\b(?:don't|do not|never|not|formerly|previously|used to)\b/i)
              fact(dimension, candidate, 'source_statement', 'unknown')
            else
              place = @lookup.recognize(candidate.strip)
              fact(dimension, candidate, 'source_statement', place ? 'verified' : 'unknown', place)
            end
          end
        end
      end
      if location.present?
        place = @lookup.recognize(location)
        items << fact('post_location', location, 'source_metadata', place ? 'inferred' : 'unknown', place)
      end
      items.uniq { |item| item.values_at('dimension', 'place', 'excerpt', 'provenance') }
    end

    def fact(dimension, excerpt, provenance, status, place = nil)
      {'dimension' => dimension, 'place' => place, 'excerpt' => excerpt.to_s.strip.first(160),
       'provenance' => provenance, 'verification' => status,
       'confidence' => {'verified' => 'explicit', 'inferred' => 'metadata_only'}.fetch(status, 'insufficient'),
       'source_url' => @source_url, 'observed_at' => @now.iso8601, 'policy_revision' => @revision}
    end

    def evaluate(snapshot, relevant, evidence, remote)
      settings = snapshot.settings
      targets = settings.fetch('targets')
      exclusions = targets.select { |target| target['priority'] == 'excluded' }
      known = relevant.select { |item| item['place'] }.uniq { |item| item['place']['id'] }
      # A precise, explicit exclusion takes precedence even over a contradictory claim.
      excluded = known.product(exclusions).find { |item, target| match_rule(item['place'], target) == true }
      return result('excluded', *excluded, evidence) if excluded

      if conflict?(known)
        conflict_evidence = evidence.map do |item|
          relevant.include?(item) && item['place'] ? item.merge('verification' => 'conflicting') : item
        end
        return result('conflicting', known.first, nil, conflict_evidence)
      end
      selected = known.min_by { |item| [item['verification'] == 'inferred' ? 1 : 0, -item['place']['parents'].length] }
      if exclusions.any? && (!selected || exclusions.any? { |target| match_rule(selected['place'], target) == RADIUS_UNSUPPORTED })
        return result('review', selected, nil, evidence, reason: 'An exclusion cannot be ruled out with the available geographic evidence.')
      end
      if relevant.any? { |item| item['verification'] == 'unknown' }
        return result('unknown', selected, nil, evidence)
      end

      remote_allowed = settings['remote_services'] || settings['coverage'] == 'remote'
      if settings['coverage'] == 'remote'
        return result(remote && remote_allowed ? 'remote' : 'outside', selected, nil, evidence)
      end
      if selected && (selected['verification'] == 'verified' || settings['matching'] == 'flexible')
        inclusions = targets - exclusions
        matched = inclusions.sort_by { |target| [target['priority'] == 'primary' ? 0 : 1, -target['place']['parents'].length] }
          .find { |target| match_rule(selected['place'], target) == true }
        return result(matched['priority'], selected, matched, evidence) if matched
        return result('secondary', selected, nil, evidence) if settings['coverage'] == 'global'
        if inclusions.any? { |target| match_rule(selected['place'], target) == RADIUS_UNSUPPORTED }
          return result('review', selected, nil, evidence)
        end
      end
      # Remote delivery never overrides an explicit excluded or unresolved
      # local requirement. Source metadata alone does not establish residence.
      if remote && remote_allowed && relevant.none? { |item| %w[service_location delivery_location property_location purchase_destination].include?(item['dimension']) }
        return result('remote', selected, nil, evidence)
      end
      return result('secondary', selected, nil, evidence) if snapshot.default_international && selected&.fetch('verification') == 'verified'
      status = targets.empty? && settings['coverage'] == 'selected' ? 'review' :
        (selected && selected['verification'] == 'verified' ? 'outside' : 'unknown')
      result(status, selected, nil, evidence)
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
        'relevance' => {'primary' => 'primary', 'secondary' => 'secondary', 'remote' => 'remote'}.fetch(status, 'unresolved')
      })
    end
  end
end
