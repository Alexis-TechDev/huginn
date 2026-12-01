module LeadIntelligence
  class IntentFilters
    DEFAULT_LOCATIONS = %w[Nigeria Lagos Abuja] + ['Port Harcourt', 'Rivers State']
    WORK_TERMS = %w[part-time contract contractor freelance temporary project-based remote hourly] + ['part time', 'project based']
    LISTS = %w[keywords exclude_keywords locations languages allowed_hosts blocked_hosts request_phrases].freeze

    def self.valid?(settings)
      settings.is_a?(Hash) && (settings.keys - LISTS - %w[location_mode]).empty? &&
        LISTS.all? do |key|
          !settings.key?(key) || (settings[key].is_a?(Array) && settings[key].size <= 50 &&
            settings[key].all? { |value| value.is_a?(String) && value.strip.present? && value.size <= 100 })
        end && %w[prefer require].include?(settings.fetch('location_mode', 'prefer'))
    end

    def initialize(settings = {})
      @settings = settings
    end

    def accepts?(conversation)
      text = [conversation.title, conversation.content].join(' ')
      return false if list('blocked_hosts').any? { |host| conversation.matches_host?(host) }
      return false if list('allowed_hosts').any? && list('allowed_hosts').none? { |host| conversation.matches_host?(host) }
      return false if (list('exclude_keywords') - WORK_TERMS).any? { |keyword| match?(text, keyword) }
      return false if list('keywords').any? && list('keywords').none? { |keyword| match?(text, keyword) }
      languages = list('languages')
      language_matches = languages.any? do |language|
        conversation.language == language || conversation.language.to_s.start_with?("#{language}-")
      end
      return false if languages.any? && !language_matches

      @settings['location_mode'] != 'require' || preferred_location?(conversation)
    end

    def preferred_location?(conversation)
      text = [conversation.location, conversation.title, conversation.content].compact.join(' ')
      list('locations', DEFAULT_LOCATIONS).any? { |location| match?(text, location) }
    end

    def request?(sentence)
      list('request_phrases').any? { |phrase| match?(sentence, phrase) }
    end

    private

    def list(key, fallback = [])
      @settings.fetch(key, fallback).map { |value| value.strip.downcase }
    end

    def match?(text, phrase)
      text.match?(/(?<![\p{Alnum}])#{Regexp.escape(phrase)}(?![\p{Alnum}])/i)
    end
  end
end
