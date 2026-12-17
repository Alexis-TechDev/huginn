require 'digest'
require 'uri'

module LeadIntelligence
  class Conversation
    class Invalid < ArgumentError; end
    COORDINATE_PAIR = /(?<![\d.])-?\d{1,3}\.\d{3,}\s*[,;]\s*-?\d{1,3}\.\d{3,}(?![\d.])/
    COORDINATE_KEY = /\A(?:lat|latitude|lon|lng|longitude|coordinates|device_location)\z/i

    attr_reader :url, :canonical_url, :title, :content, :author, :published_at, :language, :location

    def truncated?
      @truncated == true
    end

    def initialize(payload)
      data = payload.stringify_keys
      @url = (data['url'].presence || data['source_url']).to_s.strip
      parsed = URI.parse(@url)
      unless parsed.is_a?(URI::HTTP) && parsed.host.present? && !parsed.userinfo && @url.length <= 2048
        raise Invalid, 'A public HTTP(S) conversation URL is required'
      end
      raise Invalid, 'The source URL must not carry coordinates' if URI::DEFAULT_PARSER.unescape(@url).match?(COORDINATE_PAIR)

      parsed.fragment = nil
      if parsed.query
        params = URI.decode_www_form(parsed.query)
        raise Invalid, 'The source URL must not carry coordinates' if params.any? { |key, _| key.match?(COORDINATE_KEY) }
        retained = params.reject { |key, _| key.match?(/\Autm_|\A(?:fbclid|gclid)\z/i) }
        parsed.query = retained.empty? ? nil : URI.encode_www_form(retained)
      end
      @canonical_url = parsed.normalize.to_s
      @host = parsed.hostname.downcase.delete_suffix('.')
      @title = plain_text(data['title'], 255)
      @content = plain_text(data['content'].presence || data['description'].presence || @title, 30_000)
      raise Invalid, 'Conversation text is required' if @content.blank?

      author = data['author'].presence || Array(data['authors']).first
      @author = plain_text(author.is_a?(Hash) ? (author['name'] || author[:name]) : author, 255, geographic: false).presence
      @language = data['language'].to_s.downcase.tr('_', '-').presence
      @location = plain_text(data['location'], 255).presence
      date = data['date_published'].presence || data['published_at']
      @published_at = Time.zone.parse(date.to_s) if date.present?
    rescue URI::InvalidURIError, ArgumentError => error
      raise error if error.is_a?(Invalid)
      raise Invalid, 'Invalid conversation URL or publication date'
    end

    def fingerprint
      Digest::SHA256.hexdigest(canonical_url)
    end

    def fingerprints_for(business)
      scoped = Digest::SHA256.hexdigest([business, canonical_url].join(':'))
      return [scoped] if business.to_s.start_with?('client_')

      [scoped, fingerprint, *legacy_fingerprints].uniq
    end

    def matches_host?(host)
      @host == host || @host.end_with?(".#{host}")
    end

    def legacy_fingerprints
      Lead::BUSINESSES.product([url.split('#', 2).first, canonical_url]).map do |business, source_url|
        Digest::SHA256.hexdigest([business, source_url].join(':'))
      end
    end

    private

    def plain_text(value, limit, geographic: true)
      raw = value.to_s
      text = Loofah.fragment(raw.first(limit * 3)).scrub!(:prune).to_text.squish.gsub(COORDINATE_PAIR, '[coordinates omitted]')
      @truncated = true if geographic && (raw.length > limit * 3 || text.length > limit)
      text.first(limit)
    end
  end
end
