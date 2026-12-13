require 'timeout'

module LeadIntelligence
  class GeographicLookup
    class Unavailable < StandardError; end

    KINDS = %w[country state lga city town community].freeze
    LIMIT = 10
    ID_FORMAT = /\Aoffline:[a-z0-9-]{1,64}\z/

    # The sole registered adapter reads a bounded, deployment-owned catalogue.
    class Catalogue
      ENTRIES = JSON.parse(Rails.root.join('config/geographic_catalogue.json').read).index_by { |entry| entry.fetch('id') }.freeze

      def search(query)
        terms = normalize(query).split
        return [] if terms.empty?

        ENTRIES.values.filter_map do |entry|
          terms_and_aliases = normalize(([label(entry)] + entry.fetch('aliases', [])).join(' '))
          place(entry) if terms.all? { |term| terms_and_aliases.include?(term) }
        end.first(LIMIT)
      end

      def find(id)
        return unless id.is_a?(String) && ID_FORMAT.match?(id)

        entry = ENTRIES[id.delete_prefix('offline:')]
        place(entry) if entry
      end

      # Resolve a location phrase beginning with a known name. Use the common
      # administrative area for an unqualified city/LGA name shared by both.
      def recognize(text)
        name, *qualifiers = text.split(',', 4).map { |part| normalize(part) }
        return if name.blank?

        matches = ENTRIES.values.flat_map do |entry|
          names = [entry.fetch('name'), *entry.fetch('aliases', [])].map { |value| normalize(value) }
          names.filter_map do |candidate|
            [entry, candidate] if name == candidate || name.start_with?("#{candidate} ")
          end
        end
        longest = matches.map { |_, alias_name| alias_name.length }.max
        longest_matches = matches.select { |_, alias_name| alias_name.length == longest }
        entries = longest_matches.map(&:first).uniq
        return if entries.empty?

        suffix = name.delete_prefix(longest_matches.first.last).strip
        kind = suffix.split.first
        entries = entries.select { |entry| entry['kind'] == kind } if KINDS.include?(kind)
        qualifiers = qualifiers.filter_map do |part|
          matches = ENTRIES.values.select do |entry|
            ([entry['name']] + entry.fetch('aliases', [])).any? { |value| normalize(value) == part }
          end
          matches.presence
        end
        entries = entries.select do |entry|
          qualifiers.all? { |matches| ([entry, *ancestors(entry)] & matches).any? }
        end
        return place(entries.first) if entries.one?
        return if entries.empty?

        common = entries.map { |entry| [entry, *ancestors(entry)] }.reduce(:&)
        place(common.first) if common.any?
      end

      def nearby(id)
        selected = find(id)
        return unless selected

        entry = ENTRIES.fetch(id.delete_prefix('offline:'))
        inside = ENTRIES.values.select { |candidate| ancestors(candidate).include?(entry) }
        neighbors = ENTRIES.values_at(*entry.fetch('nearby', [])).compact - inside
        (inside + neighbors).first(LIMIT).map do |candidate|
          relation = inside.include?(candidate) ? 'within' : 'nearby_outside'
          place(candidate).merge('relation' => relation)
        end
      end

      def reference_points
        ENTRIES.values.filter_map do |entry|
          place(entry).merge('point' => entry['point']) if entry['point']
        end
      end

      def review_places
        ENTRIES.values.first(100).map { |entry| place(entry) }
      end

      private

      def normalize(text)
        I18n.transliterate(text).downcase.tr('^a-z0-9', ' ').squish
      end

      def ancestors(entry)
        parent = ENTRIES[entry['parent']]
        parent ? [parent, *ancestors(parent)] : []
      end

      def label(entry)
        ([entry] + ancestors(entry)).map { |part| part.fetch('name') }.uniq.join(', ')
      end

      def place(entry)
        {'id' => "offline:#{entry.fetch('id')}", 'name' => entry.fetch('name'), 'label' => label(entry),
         'kind' => entry.fetch('kind'), 'parents' => ancestors(entry).map { |parent| "offline:#{parent.fetch('id')}" },
         'provenance' => 'offline_catalogue'}
      end
    end

    def self.provider
      Catalogue.new
    end

    def initialize(provider: self.class.provider)
      @provider = provider
    end

    def search(query)
      return [] unless query.is_a?(String) && query.bytesize <= 120 && query.strip.length >= 2

      bounded { @provider.search(query.strip).first(LIMIT) }
    end

    def nearby(id)
      bounded { @provider.nearby(id)&.first(LIMIT) }
    end

    def find(id)
      bounded { @provider.find(id) }
    end

    def recognize(text)
      bounded { @provider.recognize(text) } if text.is_a?(String) && text.bytesize <= 300
    end

    def reference_points
      bounded { @provider.reference_points }
    end

    def review_places
      bounded { @provider.review_places }
    rescue Unavailable
      []
    end

    private

    def bounded(&block)
      Timeout.timeout(1, &block)
    rescue Timeout::Error, IOError, SystemCallError
      raise Unavailable, 'Geographic catalogue temporarily unavailable'
    end
  end
end
