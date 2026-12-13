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
        name, *qualifiers = text.split(',', -1).map { |part| normalize(part) }
        return if name.blank?

        entries = matching_entries(name)
        qualifiers = qualifiers.map { |part| matching_entries(part) }
        return if qualifiers.any? { |matches| !matches.one? }

        entries = entries.select do |entry|
          qualifiers.all? { |matches| ancestors(entry).include?(matches.first) }
        end
        return place(entries.first) if entries.one?
        return if entries.empty? || qualifiers.any?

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

      def countries
        ENTRIES.values.select { |entry| entry['kind'] == 'country' }.map { |entry| place(entry) }
      end

      private

      def matching_entries(phrase)
        ENTRIES.values.select do |entry|
          [entry.fetch('name'), *entry.fetch('aliases', [])].any? do |value|
            name = normalize(value)
            phrase == name || phrase == "#{name} #{entry.fetch('kind')}"
          end
        end
      end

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
