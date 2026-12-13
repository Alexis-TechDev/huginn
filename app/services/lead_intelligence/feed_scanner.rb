require 'feedjira_extension'
require 'net/http'
require 'ipaddr'
require 'resolv'
require 'timeout'

module LeadIntelligence
  class FeedScanner
    class FeedError < StandardError; end

    MAX_BYTES = 2_000_000
    MAX_ENTRIES = 50
    PUBLIC_IPV6 = IPAddr.new('2000::/3')
    RESERVED_ADDRESSES = %w[
      0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16
      172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15
      192.88.99.0/24 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3
      2001::/23 2001:db8::/32 2002::/16 3fff::/20
    ].map { |range| IPAddr.new(range) }.freeze

    Result = Struct.new(:source, :scanned, :created, :duplicate, :irrelevant, :invalid, :error, keyword_init: true) do
      def summary
        "#{scanned} scanned, #{created} new leads, #{duplicate} duplicates, #{irrelevant} irrelevant, #{invalid} invalid"
      end
    end

    def self.scan!(user, sources: user.lead_intelligence_sources)
      sources.where(user_id: user.id, enabled: true).order(:id).map do |source|
        result = scan_source(user, source)
        Source.transaction do
          membership = WorkspaceLeads.membership(user, source.business, lock: true)
          next unless membership&.can_manage_sources? && User.lock.find_by(id: user.id)&.active_for_authentication?

          current = Source.lock.find_by(id: source.id, user_id: user.id, business: source.business,
            enabled: true, feed_url: source.feed_url, name: source.name)
          next unless current

          entry = { at: Time.current.iso8601, scanned: result.scanned, created: result.created, duplicates: result.duplicate, rejected: result.irrelevant + result.invalid, error: result.error }
          attributes = {scan_history: (current.scan_history + [entry]).last(50)}
          attributes[:last_scanned_at] = Time.current unless result.error
          current.update!(attributes)
        end
        result
      end
    end

    def self.summary(results)
      totals = %i[scanned created duplicate irrelevant invalid].to_h do |field|
        [field, results.sum { |result| result[field] }]
      end
      summary = Result.new(**totals).summary
      "#{summary}, #{results.count(&:error)} source failures"
    end

    def self.scan_source(user, source)
      result = Result.new(source: source, scanned: 0, created: 0, duplicate: 0, irrelevant: 0, invalid: 0)
      membership = WorkspaceLeads.membership(user, source.business)
      unless source.user_id == user.id && user.active_for_authentication? && membership&.can_manage_sources?
        result.error = 'Inactive company or membership'
        return result
      end
      uri = Source.https_url(source.feed_url)
      raise FeedError, 'Only public HTTPS feed URLs are supported' unless uri

      scan_policy = Discovery.capture_policy(user: user, business: source.business)
      raise FeedError, 'Inactive company or membership' unless scan_policy

      entries = parse(fetch(uri))
      entries.first(MAX_ENTRIES).each do |item|
        result.scanned += 1
        begin
          status = Discovery.ingest(
            user: user, business: source.business, source: source.name, feed: source, scan_policy: scan_policy,
            payload: {
              url: item.url, title: item.title, content: item.content, description: item.summary,
              author: item.authors.first&.name, published_at: item.date_published
            }
          )
          result[status] += 1
        rescue Conversation::Invalid
          result.invalid += 1
        end
      end
      result
    rescue FeedError, Feedjira::NoParserAvailable, Nokogiri::XML::SyntaxError, SocketError,
           SystemCallError, Timeout::Error, EOFError, IOError, OpenSSL::SSL::SSLError,
           Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError => error
      result.error = error.is_a?(FeedError) ? error.message : error.class.name
      Rails.logger.warn("Lead feed #{source.id} scan failed: #{result.error}")
      result
    end
    private_class_method :scan_source

    def self.parse(body)
      document = Nokogiri::XML(body) { |options| options.strict.nonet }
      raise FeedError, 'Feed must be RSS or Atom XML without a DTD' if document.internal_subset ||
        !%w[rss feed RDF].include?(document.root&.name)

      Feedjira.parse(body).entries
    end
    private_class_method :parse

    def self.fetch(uri)
      raise FeedError, 'Only public HTTPS feed URLs are supported' unless Source.https_url(uri)

      Timeout.timeout(20) { fetch_pinned(uri) }
    rescue OutboundProxy::ConfigurationError
      raise FeedError, 'Feed egress configuration is invalid'
    end

    def self.fetch_pinned(uri)
      addresses = Resolv.getaddresses(uri.hostname).map { |address| IPAddr.new(address) }
      if addresses.empty? || addresses.any? { |address| !public_address?(address) }
        raise FeedError, 'Feed does not resolve exclusively to public addresses'
      end

      ipv4 = addresses.find(&:ipv4?)
      proxy = OutboundProxy.url
      if proxy && (!ipv4 || URI.parse(proxy).scheme != 'http')
        raise FeedError, 'The configured proxy cannot safely tunnel this pinned feed address'
      end

      # Net::HTTP uses ipaddr for CONNECT while retaining the original TLS hostname.
      http = OutboundProxy.configure_net_http(Net::HTTP.new(uri.hostname, uri.port, nil))
      http.ipaddr = (ipv4 || addresses.first).to_s
      http.use_ssl = true
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.verify_hostname = true
      http.open_timeout = 5
      http.read_timeout = 10
      http.max_retries = 0
      body = ''.b
      request = Net::HTTP::Get.new(uri, 'User-Agent' => 'HuginnLeadIntelligence/1.0', 'Accept-Encoding' => 'identity')
      http.start do |connection|
        connection.request(request) do |response|
          raise FeedError, "Feed HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

          response.read_body do |chunk|
            raise FeedError, 'Feed exceeds the size limit' if body.bytesize + chunk.bytesize > MAX_BYTES

            body << chunk
          end
        end
      end
      body
    end
    private_class_method :fetch_pinned

    def self.public_address?(address)
      (address.ipv4? || PUBLIC_IPV6.include?(address)) && RESERVED_ADDRESSES.none? { |range| range.include?(address) }
    end
    private_class_method :public_address?
  end
end
