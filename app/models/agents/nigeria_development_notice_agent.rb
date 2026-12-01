module Agents
  class NigeriaDevelopmentNoticeAgent < Agent
    include WebRequestConcern
    cannot_receive_events!
    default_schedule 'every_1d'
    description 'Checks the latest World Bank Finances One procurement records for open Nigerian development projects. Source: World Bank, Procurement Notice DS00979 (CC BY 4.0).'

    ENDPOINT = 'https://datacatalogapi.worldbank.org/dexapps/fone/api/apiservice'
    QUERY = {datasetId:'DS00979',resourceId:'RS00909',type:'json'}.freeze
    PAGE_SIZE = 1000
    def default_options
      {'disable_redirect_follow'=>true,'request_timeout'=>'45'}
    end

    def parse_body?
      true
    end

    def working?
      memory['error'].blank? && memory['last_success'].present? && Time.iso8601(memory['last_success']) > 30.hours.ago
    end

    def check
      count = Integer(page(0,1).fetch('count'))
      # The publisher's default order is by numeric record ID. Overlap the tail
      # on every poll so a failed run can be retried without advancing a cursor.
      seen = Array(memory['emitted_urls'])
      counts = {scanned:0,nigeria:0,emitted:0}
      start = [count - PAGE_SIZE * 2,0].max
      (start...count).step(PAGE_SIZE) do |skip|
        page(skip,PAGE_SIZE).fetch('data').each do |row|
          counts[:scanned] += 1
          next unless row['country_code'] == 'NG'
          counts[:nigeria] += 1
          payload = self.class.opportunity(row)
          next unless payload && !seen.include?(payload[:url])
          create_event payload: payload
          seen << payload[:url]
          counts[:emitted] += 1
        end
      end
      memory['emitted_urls'] = seen.last(2000)
      memory['last_success'] = Time.current.iso8601
      memory['error'] = nil
      memory['counts'] = counts.stringify_keys
      log "Nigeria development procurement: #{counts}"
    rescue Faraday::Error, KeyError, ArgumentError, IOError, JSON::ParserError => e
      memory['error'] = e.class.name
      error "Nigeria development procurement failed: #{e.class}"
    end

    def self.opportunity(row)
      return unless row['country_code'] == 'NG' && Agents::WorldBankPropertyAgent::OPEN_TYPES.include?(row['notice_type'])
      deadline = Date.strptime(row['deadline_date'].to_s,'%d-%b-%Y')
      published = Date.strptime(row['publication_date'].to_s,'%d-%b-%Y')
      return unless deadline >= Date.current && published <= Date.current
      title = row['bid_description'].to_s
      return unless LeadIntelligence::Classifier::BUILD.match?(title) && LeadIntelligence::Classifier::PRODUCT.match?(title)
      url = row['url'].to_s
      return unless url.match?(%r{\Ahttps://projects\.worldbank\.org/en/projects-operations/procurement-detail/OP\d+/?\z})
      {title:"#{row['notice_type']}: #{title}",content:title,url:url,location:'Nigeria',date_published:published.iso8601}
    rescue Date::Error
      nil
    end

    private

    def page(skip,top)
      response = faraday.get(ENDPOINT,QUERY.merge(skip:skip,top:top))
      raise IOError, "HTTP #{response.status}" unless response.success?
      response.body.is_a?(String) ? JSON.parse(response.body) : response.body
    end
  end
end
