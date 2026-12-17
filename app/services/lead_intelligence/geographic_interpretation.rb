module LeadIntelligence
  # A bounded interpreter of source text. Produces claims, not resolved places or
  # policy decisions. An advisory interpreter can return the same claim shape.
  class GeographicInterpretation
    Claim = Struct.new(:dimension, :candidate, :context, :stance, :required, :field, :offset, keyword_init: true)
    Interpretation = Struct.new(:claims, :limited, keyword_init: true)

    CURRENT = '(?:(?:currently|presently|temporarily|now) )?'
    REQUEST = '(?:(?:we|i) )?(?:need|want|require|am seeking|are seeking|(?:am |are )?looking for|seeking)'
    BUSINESS = '(?:company|business|office|headquarters|branch)'
    PURCHASE = "(?:#{REQUEST} (?:to )?|(?:(?:we|i) )?(?:(?:am|are) )?(?:looking to|considering) )"
    PROPERTY = '(?:(?:residential |commercial |vacant )?(?:plots?(?: of land)?|land|propert(?:y|ies)|house|home|apartment|real estate))'
    OWN_BUSINESS_PURPOSE = /\A#{REQUEST} .+ for (?:my|our) #{BUSINESS} (?:in|at) (.+)\z/i
    STATEMENTS = {
      'residence' => /\A(?:i|we) #{CURRENT}(?:(?:live|reside) #{CURRENT}|(?:am|are) #{CURRENT}(?:based |living |staying |located )?)in (.+)\z/i,
      'business_location' => /\A(?:our|my|the) #{BUSINESS} #{CURRENT}(?:(?:(?:is|are) )?#{CURRENT}(?:based |located )?|operates )in (.+)\z/i,
      'post_location' => /\A(?:post location|posted from)\s*[: ]\s*(.+)\z/i,
      'purchase_destination' => /\A(?:#{PURCHASE})?(?:(?:buy|purchase|acquire|invest in) )?(?:an? |the )?#{PROPERTY} (?:in|at) (.+)\z/i,
      'property_location' => /\A(?:the |this |our )?#{PROPERTY} (?:is )?#{CURRENT}(?:located |situated )?(?:in|at) (.+)\z/i,
      'delivery_location' => /\A(?:(?:please )?deliver|delivery|ship|shipping|(?:we |i )?need (?:delivery|shipping)) (?:to|in) (.+)\z/i,
      # The phrase before the location must describe the requested service.
      'service_location' => /\A(?:#{REQUEST} |(?:work|service|project|installation) (?:is |will be )?(?:located )?)([^.!?]+?)\z/i
    }.freeze
    SERVICE_DESTINATION = /\A(?:(?:a|an|the|some|professional|experienced) )*[\p{L}\d-]+(?: [\p{L}\d-]+){0,7}? (?:in|at) (.+)\z/i
    REMOTE_MENTION = /\b(?:remote(?:ly)?|work from anywhere|online training)\b/i
    REMOTE_ACCEPT = /\A(?:(?:we|i) (?:are |am )?)?(?:open to remote(?: work| service)?|(?:can|may) work remotely|accept remote (?:work|delivery)|(?:prefer|need|require) (?:fully )?remote (?:work|delivery|service)|remote (?:work |delivery |service )?(?:is )?(?:fine|okay|accepted|allowed|welcome|permitted)|fully remote|remote(?:[- ]only| required)|must (?:be remote|work remotely)|work from anywhere)\z/i
    REMOTE_REQUEST = /\A#{REQUEST} (?:an? )?(?:fully )?remote (?:developer|development|position|service|work|training)\z/i
    REMOTE_REQUIRED = /\b(?:fully remote|remote[- ]only|remote (?:only|required)|must (?:be remote|work remotely)|require remote)\b/i
    IN_PERSON = /\A(?:#{REQUEST} )?(?:an? )?(?:on[- ]site|in[- ]person)(?: (?:work|meeting|service|installation|training)(?: (?:in|at) .+)?)?(?: only|required)?\z/i
    NEGATIVE = /\b(?:not|never|no|cannot|can't|can’t|won't|won’t|outside|anywhere except|excluding|do not)\b/i
    HISTORICAL = /\b(?:formerly|previously|in the past|used to work|was formerly|were based|was in|were in|used to|last (?:year|month)|was based|lived in|resided in|was located)\b/i
    CONDITIONAL = /\b(?:if|unless|subject to|pending|once|contingent on|depending on|provided(?: that)?|only when|as long as|might|could|would|perhaps|maybe|suppose|assuming|hypothetically)\b/i
    REFERENCE = /\b(?:inspired by|modelled on|modeled on|based on (?:a|the)|like (?:the|a|an|one)|similar to|unlike|compared (?:with|to)|as an example|for example|near (?:my|our|the) (?:family|friend|office)|(?:my|our) (?:family|friend|client|relative|partner|supplier|vendor|cousin))\b/i
    QUESTION = /\A(?:is|are|can|could|would|should|will|do|does|did|where|what|how|anyone|does anyone)\b/i
    LOCATION = /\b(?:in|at|near|outside|within|around)\s+\S/i
    SHIPPING_LOCATION = /\b(?:deliver(?:y)?|ship(?:ping)?)\b.*\bto\s+\S/i
    LOCATION_LIST = /\s+(?:or|and) (?:in |at )?/i
    SUBJECT_JOIN = /\s+(?:but|and)\s+(?=(?:i|we|my|our|the property|the office|the business|the company|delivery|remote|must)\b)/i
    MAX_CLAUSES = 150
    MAX_CLAUSE_LENGTH = 500
    MAX_CLAIMS = 64

    # Scope conditions and questions before splitting coordinated predicates.
    def call(conversation)
      claims = []
      count = 0
      {'title' => conversation.title, 'content' => conversation.content}.each do |field, source|
        source.scan(/[^.!?;]+[.!?;]*/) do |sentence|
          start = Regexp.last_match.begin(0)
          conditional = sentence.match?(CONDITIONAL)
          question = sentence.include?('?') || sentence.strip.match?(QUESTION)
          cursor = 0
          sentence.split(SUBJECT_JOIN).each do |part|
            count += 1
            return Interpretation.new(claims: [], limited: true) if count > MAX_CLAUSES || part.length > MAX_CLAUSE_LENGTH

            context = part.strip
            next if context.empty?

            position = sentence.index(context, cursor)
            cursor = position + context.size
            interpret(context, question, conditional).each do |claim|
              claim.field = field
              claim.offset = start + position
              claims << claim
            end
            return Interpretation.new(claims: [], limited: true) if claims.size > MAX_CLAIMS
          end
        end
      end
      Interpretation.new(claims: claims, limited: false)
    end

    private

    # Normalize current-time adjuncts and fronted place complements for parsing
    # only. Evidence retains its original field, wording and character position.
    def proposition(text)
      text = text.sub(/\A(?:currently|presently|now|at present|as of now|these days)\b,?\s+/i, '')
      if (fronted = /\A(?:in|at) (.+?), ((?:we|i|my|our)\b.+)\z/i.match(text))
        return "#{fronted[2]} in #{fronted[1]}"
      end
      if (inversion = /\A(.+?) is where ((?:we|i|my|our)\b.+)\z/i.match(text))
        return "#{inversion[2]} in #{inversion[1]}"
      end
      text
    end

    def interpret(context, question, conditional)
      text = context.sub(/[.!?;]+\z/, '').sub(/\ATEST ONLY:\s*/i, '').strip
      stance = stance_for(text, question)
      stance = 'conditional' if conditional && stance == 'affirmative'
      text = proposition(text)
      claims = STATEMENTS.flat_map do |dimension, pattern|
        candidate = text[pattern, 1]
        candidate ||= text[OWN_BUSINESS_PURPOSE, 1] if dimension == 'business_location'
        if dimension == 'service_location'
          # Property requests carry their own destination semantics.
          next [] if text.match?(/\b#{PROPERTY}\b/i)

          candidate = candidate && service_destination(candidate)
        end
        next location_claims(dimension, candidate, context, stance) if candidate

        []
      end
      if claims.empty? && (text.match?(LOCATION) || text.match?(SHIPPING_LOCATION) || stance == 'incidental')
        dimension = unresolved_dimension(text, stance)
        claims << Claim.new(dimension: dimension, context: context, stance: stance == 'affirmative' ? 'unsupported' : stance) if dimension
      end
      if text.match?(REMOTE_MENTION)
        claims << remote_claim(text, context, stance)
      elsif stance == 'affirmative' && text.match?(IN_PERSON)
        claims << Claim.new(dimension: 'remote_service', context: context, stance: 'negative')
      end
      claims
    end

    def stance_for(text, question)
      return 'question' if question || text.match?(QUESTION)
      if (historical = HISTORICAL.match(text))
        return historical.pre_match.match?(LOCATION) ? 'unsupported' : 'historical'
      end
      return 'unsupported' if (reference = REFERENCE.match(text)) && reference.pre_match.match?(LOCATION)
      return 'comparative' if text.match?(/\b(?:compared (?:with|to)|unlike|similar to)\b/i)
      return 'reference' if text.match?(REFERENCE) || text.match?(/\A(?:their|his|her)\b/i)
      return 'incidental' if text.match?(/\A(?:i|we) (?:visited|travelled to|traveled to|vacationed in)\b/i)
      return 'conditional' if text.match?(CONDITIONAL)
      return 'negative' if text.match?(NEGATIVE)

      'affirmative'
    end

    def service_destination(text)
      text = text.sub(/\A(?:to (?:build|create|develop|install|design) )/i, '')
      text = text.sub(/ for (?:my|our) #{BUSINESS} (?:in|at) .+\z/i, '')
      # Prevent modifiers of the requested object from turning their location
      # into the service destination.
      return if text.match?(/\b(?:like|similar|example|one|existing|previous|for|from|but|that|which|inspired|modeled|modelled|referencing|featuring|showcasing|mentioning|about|by|near|as|of|based|using|matching|with|resembling)\b/i)

      text[SERVICE_DESTINATION, 1]
    end

    def unresolved_dimension(text, stance)
      return 'reference_location' if %w[reference comparative incidental].include?(stance) || text.match?(/\A(?:their |his |her |(?:my|our) (?:family|friend|client|relative|partner)\b)/i)
      return 'business_location' if text.match?(/\A(?:our|my|the) #{BUSINESS}\b/i)
      return 'residence' if text.match?(/\A(?:i|we)\b.{0,45}\b(?:live|lived|reside|resided|based|staying|located|residing|living)\b/i)
      return 'purchase_destination' if text.match?(/\A(?:i |we )?(?:need|want|seek|buy|purchase|invest|looking)\b.*\b#{PROPERTY}\b/i)
      return 'property_location' if text.match?(/\A(?:the |this |our )?#{PROPERTY}\b/i)
      return 'delivery_location' if text.match?(/\A(?:please )?(?:deliver|ship)/i)
      return 'service_location' if text.match?(/\A#{REQUEST}\b/i)
    end

    def location_claims(dimension, candidate, context, stance)
      return [Claim.new(dimension: 'reference_location', candidate: candidate, context: context, stance: stance)] if %w[reference comparative incidental].include?(stance)

      # Keep all alternatives. A mixed proposition must not lose a qualifier.
      candidates = candidate.split(LOCATION_LIST)
      return [Claim.new(dimension: dimension, context: context, stance: 'unsupported')] if candidates.empty? || candidates.size > 4

      candidates.map do |place|
        Claim.new(dimension: dimension, candidate: place.strip.sub(/\Athe\s+/i, ''), context: context, stance: stance)
      end
    end

    def remote_claim(text, context, stance)
      if stance == 'affirmative'
        stance = if text.match?(REMOTE_ACCEPT) || text.match?(REMOTE_REQUEST)
                   'affirmative'
                 else
                   'discussion'
                 end
      end
      Claim.new(dimension: 'remote_service', context: context, stance: stance,
        required: stance == 'affirmative' && (text.match?(REMOTE_REQUIRED) || text.match?(REMOTE_REQUEST)))
    end
  end
end
