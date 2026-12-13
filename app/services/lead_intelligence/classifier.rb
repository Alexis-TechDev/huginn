module LeadIntelligence
  class Classifier
    SERVICES = {
      'business automation' => ['devforge', /\b(?:business automation|workflow automation|process automation|automate (?:our |my )?(?:workflow|invoicing|operations|data entry|business processes))\b/i],
      'website development' => ['devforge', /\b(?:web ?sites?|web design(?:er)?|web developer|web designer|wordpress develop\w*|wordpress|e-commerce development|web development|landing pages?|e-commerce (?:stores?|sites?))\b/i],
      'software development' => ['devforge', /\b(?:software(?: engineer(?:ing)?| develop\w*)?|web (?:apps?|applications?)|business portals?|saas (?:applications?|platforms?)|application (?:maintenance|upgrades?)|(?:build|develop|maintain|redesign) (?:an? |our |my |the )?(?:app|application)|app develop\w*|saas|portal development|digital development partner|content management system|custom (?:app|system)|(?:react|next\.js|node\.js) developer|developer for my startup|full.stack developer|backend develop\w*)\b/i],
      'mobile application development' => ['devforge', /\b(?:(?:mobile|android|ios) (?:apps?|applications?|develop\w*)|flutter develop\w*)\b/i],
      'UI/UX design' => ['devforge', /\b(?:ui\s*\/\s*ux|ux design\w*|ui design\w*|user experience design\w*|product designer)\b/i],
      'cybersecurity services' => ['devforge', /\b(?:cyber\s?security|security audit|security consultant|security assessment)\b/i],
      'data analysis' => ['devforge', /\b(?:data analys[ti]\w*|data engineering|business intelligence|analytics consulting)\b/i],
      'technology training' => ['devforge', /\b(?:coding|programming|(?:it|tech(?:nology)?) training|web development|full.stack|prompt engineering|python)\b/i],
      'land purchase' => ['properties', /\b(?:land|plots?|residential plots?|building plots?|land acquisition)\b/i],
      'property sourcing' => ['properties', /\b(?:property|properties|houses?|homes?|residential real estate|apartments?|real estate agents?|realtors?)\b/i],
      'real estate investment' => ['properties', /\b(?:real estate invest\w*|property invest\w*|invest(?:ing)? in (?:\w+ ){0,2}(?:property|real estate))\b/i],
      'real estate consultancy' => ['properties', /\b(?:real estate consult\w*|property consult\w*|land documentation|property valuation|real estate advisory|real estate valuation)\b/i]
    }.freeze
    REQUEST = /\b(?:i|we|my (?:company|business))\s+(?:need|want|would like|am looking|are looking)\b|\b(?:looking (?:for|to)|seeking|can anyone recommend|any recommendations|where can (?:i|we) buy|how can (?:i|we) (?:buy|learn|find))\b/i
    OFFER = /\b(?:for sale|seeking work|available for hire|i (?:offer|provide|sell)|we (?:offer|provide|sell)|selling my|looking for (?:a buyer|buyers|clients|customers|a job|work)|plots? available|agents? wanted|buy from us|we are selling|i am selling|book a consultation|contact us today|limited.time offer|we build websites|hire our team|buy now|plots? selling fast)\b/i
    NEGATION = /\b(?:no longer|not looking|not interested|don['’]t (?:need|want)|do not (?:need|want))\b/i
    URGENT = /\b(?:asap|urgently|this week|ready to buy|budget(?:ed)?\s*[:\d$₦])\b/i
    EXPLORATORY = /\b(?:considering|thinking about|exploring)\b/i

    JOB_SEEKER = /\b(?:seeking (?:work|employment)|looking for (?:a |an? remote |remote |part.time )?(?:developer )?(?:job|work|employment)|available for (?:hire|part.time|freelance|projects)|want (?:software |web )?development contracts)\b/i
    SELLER = /\b(?:hire me|contact (?:me|us)|buy (?:our|your) (?:land|plot)|dm (?:me|us) (?:to buy|for prices?)|plots? (?:selling|available)|selling (?:plots?|land)|own (?:a |your )?plot|(?:looking (?:for|to buy)|need) (?:affordable )?land.{0,60}\?\s*(?:call|contact|we))\b/i
    INFO = /\A(?:show hn:|press release:|sponsored:|advertisement:|tutorial:|how to |guide to )/i
    NON_BUILD_ROLE = /\b(?:marketing|marketer|sales support|technical support|support specialist|content writer|seo specialist|social media manager|wordpress administrat\w*)\b/i
    BUILD = /\b(?:build(?:ing)?|redesign(?:ing)?|develop(?:er|ers|ment|ing)?|maintain(?:ing)?|maintenance|implement(?:ation|ing)?|upgrad(?:e|ing))\b/i
    PRODUCT = /\b(?:websites?|web sites?|apps?|applications?|platforms?|software|portals?|wordpress|saas|web|e-commerce)\b/i
    DIRECT_NEED = /\b(?:needs?|wants?|seeking|looking for)\s+(?:(?:a|an|new|business|company|residential|affordable|commercial|custom|mobile|professional|freelance|web|software)\s+){0,4}(?:website|app(?:lication)?|plot|land|property|developer|software|portal|platform)\b/i
    ONLINE_REQUEST = /\b(?:put|get|bring) (?:my|our) (?:business|shop|store) online\b/i
    BROKEN_STORE = /\bmy (?:current |previous )?(?:web )?developer (?:disappeared|left|quit)\b.{0,70}\b(?:my |our )?(?:online )?(?:store|website|checkout) (?:is broken|stopped working|is down)\b/i
    RECOMMENDATION = /\b(?:who (?:can build|knows a good)|where can (?:i|we) learn|need someone to|need a developer for my startup)\b/i

    def self.direction(conversation, businesses:, filters: IntentFilters.new)
      return 'buyer_hiring' if call(conversation, businesses: businesses, filters: filters)
      text = [conversation.title, conversation.content].join(' ')
      return 'job_seeker' if JOB_SEEKER.match?(text)
      return 'seller_provider' if OFFER.match?(text) || SELLER.match?(text)
      return 'informational' if INFO.match?(text.strip) || text.match?(/\b(?:article|tutorial|news report)\b/i)
      return 'buyer_hiring' if text.match?(/\b(?:we|i) (?:need|are looking for|am looking for|are hiring|seek)\b/i) && text.match?(NON_BUILD_ROLE)
      'unknown'
    end

    def self.call(conversation, businesses:, filters: IntentFilters.new({ 'locations' => [] }))
      text = [conversation.title, conversation.content].uniq.join('. ')
      return if INFO.match?(conversation.content) || INFO.match?(conversation.title) || INFO.match?(text.strip)
      return if text.match?(/\b(?:looking to buy|need) (?:affordable )?land[^?]*\?\s*(?:call|contact|we (?:offer|have|sell)|our (?:plots|estate))/i)

      if conversation.matches_host?('facebook.com')
        return if [OFFER, SELLER, JOB_SEEKER, NEGATION].any? { |pattern| text.match?(pattern) }
        return if text.match?(/\b(?:like and share|tag three friends|comment (?:yes|below) to|dm (?:me|us) for)\b/i)
      end
      client = Business.find_by(key: businesses.first, active: true) if businesses.one? && businesses.first.to_s.start_with?('client_')
      text.split(/[.!?;\n]+|\s+but\s+/i).each do |sentence|
        next if sentence.match?(OFFER) || sentence.match?(NEGATION) || JOB_SEEKER.match?(sentence) || SELLER.match?(sentence)
        procurement = conversation.matches_host?('projects.worldbank.org') &&
          Agents::WorldBankPropertyAgent::OPEN_TYPES.any? { |type| sentence.start_with?("#{type}:") } &&
          (Agents::WorldBankPropertyAgent.property_subject?(sentence) ||
           (BUILD.match?(sentence) && PRODUCT.match?(sentence)))
        tender = conversation.matches_host?('standstill.uk') && sentence.strip == conversation.title &&
          sentence.match?(/\b(?:development partner|website design,? build|website redesign|web application development)\b/i) &&
          open_tender?(sentence)
        repair = BROKEN_STORE.match?(sentence)
        online = ONLINE_REQUEST.match?(sentence) && sentence.match?(REQUEST)
        requested = online || repair || sentence.match?(RECOMMENDATION) || tender || procurement || sentence.match?(REQUEST) || sentence.match?(DIRECT_NEED) || sentence.match?(/\b(?:web|software|app) developer needed\b/i) || filters.request?(sentence)
        next unless requested || sentence.match?(EXPLORATORY)

        matches = SERVICES.select { |_service, (business, pattern)| businesses.include?(business) && sentence.match?(pattern) }
        if client
          client.search_terms.each do |term|
            pattern = /(?<![[:alnum:]])#{Regexp.escape(term)}(?![[:alnum:]])/i
            matches[term] = [client.key, pattern] if pattern.match?(sentence)
          end
        end
        if businesses.include?('devforge')
          matches['website development'] = ['devforge', ONLINE_REQUEST] if online
          matches['website maintenance'] = ['devforge', BROKEN_STORE] if repair
        end
        matches.delete_if do |service, (key, _)|
          next false unless key == 'devforge'
          training = sentence.match?(/\b(?:learn|training|course|tutor)\b/i)
          next !training if service == 'technology training'
          next true if training && service == 'website development' && sentence.match?(/learn|training/i)
          next false unless ['website development', 'software development', 'mobile application development'].include?(service)
          explicit = online || tender || sentence.match?(/\b(?:react|next\.js|node\.js) developer|developer for my startup|web designer\b/i) || (sentence.match?(BUILD) && sentence.match?(PRODUCT))
          next true if NON_BUILD_ROLE.match?(sentence)
          next true if NON_BUILD_ROLE.match?(conversation.title) && !sentence.match?(/\b(?:we|i) (?:need|want|seek) .{0,60}\b(?:build|redesign|develop|maintain)\b/i)
          !(explicit || sentence.match?(DIRECT_NEED))
        end
        if matches.values.any? { |business, _| business == 'properties' }
          next if sentence.match?(/\b(?:(?:looking|want|need) to (?:sell|let|rent)|(?:need|seeking|want) (?:a |more )?(?:buyers?|tenants?)|to rent|for rent|landlord seeking)\b/i)
        end
        next if matches.empty? || matches.values.map(&:first).uniq.size != 1

        service, (business, _) = matches.max_by { |name, (_, pattern)| [sentence.match(pattern)[0].length, name.length] }
        score = if sentence.match?(URGENT)
                  85
                elsif requested
                  65
                else
                  35
                end
        if !client && filters.preferred_location?(conversation)
          geography = [conversation.location, text].compact.join(' ')
          score += if business == 'devforge' && geography.match?(/\b(?:lagos|abuja|port harcourt|rivers state)\b/i)
                     10
                   elsif business == 'devforge'
                     8
                   elsif geography.match?(/\bport harcourt\b/i)
                     10
                   elsif geography.match?(/\brivers state\b/i)
                     8
                   else
                     4
                   end
        end
        return {
          business: business, intent: service, score: score,
          ai_explanation: 'Rules detected an explicit request.',
          response_draft: draft(business, service, client&.name)
        }
      end
      nil
    end

    def self.open_tender?(title)
      closing = title[/\bcloses (\d{1,2} [A-Za-z]{3} \d{4})/i, 1]
      closing && Date.strptime(closing,'%d %b %Y') >= Date.current
    rescue Date::Error
      false
    end
    private_class_method :open_tender?

    def self.draft(business, service, name = nil)
      name ||= business == 'devforge' ? 'DFS DevForge' : 'Alexis Prime Properties'
      "Hi, I saw your post about #{service}. I’m the AI assistant for #{name}. Would you be open to sharing a little more about what you’re looking for?"
    end
    private_class_method :draft
  end
end
