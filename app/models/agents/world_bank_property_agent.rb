module Agents
  class WorldBankPropertyAgent < Agent
    include WebRequestConcern
    cannot_receive_events!
    default_schedule 'every_1d'
    description 'Monitor published World Bank procurement requests for land acquisition, property sourcing and real estate advice. Checks Nigeria and worldwide search results. Keeps only open requests with a future deadline and a matching procurement title.'
    ENDPOINT = 'https://search.worldbank.org/api/v2/procnotices'
    OPEN_TYPES = ['Request for Expression of Interest', 'Invitation for Bids', 'Request for Quotations', 'Request for Bids', 'Request for Proposals'].freeze
    SUBJECT = /\b(?:land acquisition|acquisition of land|purchase of (?:land|residential plots)|property (?:sourcing|valuation|consultancy)|real estate (?:advisory|consultancy|valuation))\b/i
    def self.property_subject?(title)
      SUBJECT.match?(title) && !title.match?(/\b(?:software|platform|(?:information|management|tracking) system|database|digital tool)\b/i)
    end

    def default_options
      {'disable_redirect_follow'=>true, 'request_timeout'=>'20'}
    end
    def parse_body?
      true
    end
    def working?
      memory['error'].blank? && memory['last_success'].present? && Time.iso8601(memory['last_success']) > 30.hours.ago
    end
    def check
      counts = {'scanned'=>0,'matched'=>0,'emitted'=>0}
      seen = Array(memory['seen'])
      [{'project_ctry_name_exact'=>'Nigeria'}, {'qterm'=>'land acquisition'}, {'qterm'=>'property valuation'}].each do |filter|
        response = faraday.get(ENDPOINT, {format:'json', rows:50}.merge(filter))
        raise IOError, "HTTP #{response.status}" unless response.success?
        body = response.body
        if body.is_a?(String)
          raise IOError, 'response exceeds 16 MiB' if body.bytesize > 16.megabytes
          body = JSON.parse(body)
        end
        rows = body.is_a?(Hash) && body['procnotices']
        raise IOError, 'unexpected notice list' unless rows.is_a?(Array)
        rows.each do |row|
          counts['scanned'] += 1
          next unless OPEN_TYPES.include?(row['notice_type']) && row['notice_status'] == 'Published'
          next unless self.class.property_subject?(row['bid_description'].to_s)
          deadline = Date.iso8601(row['submission_deadline_date'].to_s.first(10)) rescue nil
          next unless deadline && deadline > Date.current
          id = row['id'].to_s
          next unless id.match?(/\AOP\d+\z/)
          counts['matched'] += 1
          next if seen.include?(id)
          create_event payload: {url:"https://projects.worldbank.org/en/projects-operations/procurement-detail/#{id}",
            title:"#{row['notice_type']}: #{row['bid_description']}", content:row['bid_description'],
            location:row['project_ctry_name'], author:row['contact_organization'], date_published:row['noticedate']}
          seen << id
          counts['emitted'] += 1
        end
      end
      memory['seen'] = seen.last(500)
      memory['last_success'] = Time.current.iso8601
      memory['error'] = nil
      log "World Bank property procurement: #{counts}"
    rescue Faraday::Error, IOError, JSON::ParserError => e
      memory['error'] = e.is_a?(IOError) ? e.message : e.class.name
      error "World Bank property poll failed: #{memory['error']}"
    ensure
      memory['counts'] = counts
    end
  end
end
