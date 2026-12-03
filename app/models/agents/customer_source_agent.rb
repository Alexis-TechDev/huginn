require 'net/http'

module Agents
  class CustomerSourceAgent < Agent
    cannot_receive_events!
    cannot_create_events!
    default_schedule 'every_1d'
    description 'Read-only customer discovery. Edit queries and locations in Options. Results pass through the CRM classifier before an internal alert.'
    PLATFORMS = %w[hn_search myjobmag facebook_page facebook_comments].freeze
    MAX_AGE = 30.days
    def default_options
      {'platform'=>'hn_search','business'=>'devforge','queries'=>['seeking freelancer'],'locations'=>[]}
    end

    def validate_options
      errors.add(:base,'Unknown platform or business') unless PLATFORMS.include?(options['platform']) && LeadIntelligence::Lead::BUSINESSES.include?(options['business'])
      %w[queries locations].each do |key|
        values = options[key]
        errors.add(:base,"Invalid #{key}") unless values.is_a?(Array) && values.size <= 30 && values.all? { |s| s.is_a?(String) && s.strip.present? && s.size <= 140 }
      end
      errors.add(:base,'At least one search query is required') if options['platform']=='hn_search' && options['queries'].blank?
      if options['platform'] == 'facebook_comments' && !disabled? &&
          (memory['verified_at'].blank? || memory['verified_page'] != options['page_id'] || memory['verified_credential'] != credential_name)
        errors.add(:base, 'Verify comment access with lead_intelligence:prepare_facebook_comments before enabling')
      end
      if %w[facebook_page facebook_comments].include?(options['platform']) && options['page_id'].present? && !options['page_id'].to_s.match?(/\A[1-9]\d{0,24}\z/)
        errors.add(:base,'Invalid Page ID')
      end
    end

    def verify_facebook_comments!
      raise IOError, 'Expected a comments source' unless options['platform'] == 'facebook_comments'
      each_candidate { |_payload, _context| } # Verify Graph edges without CRM ingestion.
      memory['verified_page'] = options['page_id']
      memory['verified_credential'] = credential_name
      memory['error'] = nil
      memory['verified_at'] = Time.current.iso8601
    end

    def working?
      memory['error'].blank? && memory['last_success'].present? && Time.iso8601(memory['last_success']) > 30.hours.ago
    end

    def credential_name
      base = "facebook_page_token_#{options['business']}"
      options['asset_credential'].to_s == "#{base}_#{options['page_id']}" ? options['asset_credential'] : base
    end

    def authentication
      return 'Public' unless %w[facebook_page facebook_comments].include?(options['platform'])
      return 'Page ID or token missing' if options['page_id'].blank? || !user.user_credentials.exists?(credential_name:credential_name)
      memory['error'].presence || (memory['last_success'] ? 'Last scan authorized' : memory['verified_at'] ? 'Read access verified' : 'Configured, unverified')
    end

    def check
      counts = Hash.new(0)
      business = options.fetch('business')
      raise IOError, 'Inactive business membership' unless user.lead_intelligence_businesses.where(active:true,key:business).exists?
      providers = Agents::LeadDiscoveryAgent.providers_for(user,business)
      filters = LeadIntelligence::IntentFilters.new
      seen = {}
      if options['platform'] == 'facebook_comments'
        %w[scanned posts_inspected comments_retrieved replies_retrieved qualified rejected duplicates].each { |key| counts[key] = 0 }
      end
      each_candidate(counts) do |payload, facebook|
        counts['scanned'] += 1
        unless payload
          counts['rejected'] += 1
          next
        end
        conversation = LeadIntelligence::Conversation.new(payload)
        if seen[conversation.fingerprint]
          counts['overlap'] += 1
          next
        end
        seen[conversation.fingerprint] = true
        text = [conversation.title, conversation.content, conversation.location].compact.join(' ')
        located = options['locations'].empty? || options['locations'].any? { |place| text.match?(/(?<![[:alnum:]])#{Regexp.escape(place)}(?![[:alnum:]])/i) }
        eligible = located && conversation.published_at && conversation.published_at.between?(MAX_AGE.ago, 10.minutes.from_now)
        status = eligible && LeadIntelligence::Discovery.ingest(user:user,source:name,business:business,payload:payload,providers:providers,filters:filters,facebook:facebook)
        key = {created:'qualified',duplicate:'duplicates'}[status] || 'rejected'
        counts[key] += 1
      rescue LeadIntelligence::Conversation::Invalid
        counts['rejected'] += 1
      end
      memory['last_success'] = Time.current.iso8601
      memory['error'] = nil
    rescue LeadIntelligence::FeedScanner::FeedError, IOError, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, JSON::ParserError, KeyError, Nokogiri::XML::SyntaxError => e
      memory['error'] = e.instance_of?(IOError) ? e.message : e.class.name
      error "Customer source scan failed: #{memory['error']}"
    ensure
      memory['counts'] = counts
      memory['last_attempt'] = Time.current.iso8601
    end

    private

    def each_candidate(counts = nil)
      case options['platform']
      when 'hn_search'
        options['queries'].each do |query|
          page = get_json('https://hn.algolia.com/api/v1/search_by_date',query:query,hitsPerPage:20,numericFilters:"created_at_i>#{MAX_AGE.ago.to_i}")
          raise IOError,'Unexpected search result format' unless page['hits'].is_a?(Array)
          page.fetch('hits').each do |hit|
            id = hit['objectID'].to_s
            text = hit['comment_text'].presence || hit['story_text']
            # A search hit can quote a customer, praise a product or describe an old job.
            # Only consider original first-person requests or an explicit hiring header.
            next yield(nil) unless id.match?(/\A\d+\z/) && text.to_s.match?(/\b(?:i|we) (?:need|want to buy|am looking|are looking|are hiring)|\bseeking freelancer\b|\bwhere can i buy/i)
            original = get_json("https://hacker-news.firebaseio.com/v0/item/#{id}.json")
            next yield(nil) unless original.is_a?(Hash) && original['id'].to_s==id && !original['deleted'] && !original['dead'] && original['time'].is_a?(Integer) && original['text'].present?
            if options['business']=='devforge' && !original['text'].match?(/\b(?:hire|hiring|freelanc\w*|contractor|agency|paid project|developer needed|looking for (?:an? )?(?:web |app |software )?developer)\b/i)
              next yield(nil)
            end
            yield({url:"https://news.ycombinator.com/item?id=#{id}",title:original['title'],content:original['text'],author:original['by'],published_at:Time.at(original['time']).utc.iso8601})
          end
        end
      when 'myjobmag'
        body = LeadIntelligence::FeedScanner.fetch(URI('https://www.myjobmag.com/feeds/ng/jobsxml_by_categories.xml'))
        xml = Nokogiri::XML(body) { |cfg| cfg.strict.nonet }
        raise IOError,'Unexpected RSS format' unless xml.root&.name=='rss' && !xml.internal_subset && xml.at_xpath('/rss/channel')
        xml.xpath('/rss/channel/item').first(100).each do |row|
          url,title,content,published,location,company,expiry = %w[link title description pubDate location company expiryDate].map { |field| row.at_xpath(field)&.text }
          # This publisher also carries ordinary vacancies and bundles of unrelated jobs.
          next yield(nil) unless company.present? && title.to_s.downcase.end_with?(" at #{company.downcase}")
          next yield(nil) if expiry.present? && (Date.parse(expiry) < Date.current rescue true)
          next yield(nil) unless url.to_s.match?(%r{\Ahttps://www\.myjobmag\.com/a_fields\.php\?id=\d+\z}) && [title,content].join(' ').match?(/\b(?:contract(?:or)?|freelanc\w*|project.based|request for (?:proposal|quotation)s?|short.term)\b/i)
          yield({url:url,title:title,content:content,location:location,published_at:published})
        end
      when 'facebook_page', 'facebook_comments'
        id = options['page_id'].to_s
        token = user.user_credentials.find_by(credential_name:credential_name)&.credential_value
        raise IOError,'Page ID or token missing' unless id.match?(/\A[1-9]\d{0,24}\z/) && token.present?
        read = ->(url, params) { get_json(url, params, token) }
        LeadIntelligence::FacebookReader.new(id, read).each(options['platform'], counts: counts) do |payload, context|
          context&.merge!('adapter'=>options['platform'], 'agent_id'=>self.id)
          yield payload, context
        end
      end
    end

    def get_json(endpoint,params={},token=nil)
      uri = URI(endpoint)
      uri.query = URI.encode_www_form(params) if params.any?
      request = Net::HTTP::Get.new(uri)
      request['Authorization'] = "Bearer #{token}" if token
      body = +''
      client = OutboundProxy.configure_net_http(Net::HTTP.new(uri.host,443))
      client.use_ssl = true
      client.open_timeout = 6
      client.read_timeout = 15
      client.start do |http|
        http.request(request) do |response|
          unless response.is_a?(Net::HTTPSuccess)
            raise IOError, 'Meta authorization failed (HTTP 401). Verify or renew the Page credential.' if token && response.code == '401'
            raise IOError, "HTTP #{response.code}"
          end
          response.read_body do |chunk|
            raise IOError,'Response too large' if body.bytesize + chunk.bytesize > 2.megabytes
            body << chunk
          end
        end
      end
      result = JSON.parse(body)
      raise IOError,'Unexpected API response' unless result.is_a?(Hash) || (endpoint.start_with?('https://hacker-news.firebaseio.com/') && result.nil?)
      result
    end
  end
end
