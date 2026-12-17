module LeadIntelligence
  # Inventory names independently of the interpreter. Keep offsets in the
  # original sanitized field even when transliteration changes word lengths.
  class GeographicCoverage
    NON_COMMERCIAL = %w[historical reference comparative incidental].freeze
    NAMES = GeographicLookup::Catalogue::ENTRIES.values.flat_map do |entry|
      [entry.fetch('name'), *entry.fetch('aliases', [])]
    end.map { |name| I18n.transliterate(name).downcase.scan(/[a-z0-9]+/) }
      .uniq.sort_by { |words| -words.length }.group_by(&:first).freeze

    def self.verify(conversation, interpretation)
      return if conversation.truncated? || interpretation.limited

      claims = interpretation.claims.dup
      fields = {'title' => conversation.title, 'content' => conversation.content}
      return if claims.size > GeographicInterpretation::MAX_CLAIMS
      return unless claims.all? do |claim|
        source = fields[claim.field]
        source && claim.offset.is_a?(Integer) && claim.offset >= 0 && claim.context.present? &&
          source[claim.offset, claim.context.size] == claim.context &&
          (!claim.candidate || claim.context.include?(claim.candidate))
      end

      fields.each do |field, source|
        mentions(source).each do |offset, name|
          next if claims.any? { |claim| covers?(claim, field, offset, name) }

          return if claims.size >= GeographicInterpretation::MAX_CLAIMS
          claims << GeographicInterpretation::Claim.new(field: field, offset: offset, dimension: 'unresolved_location',
            candidate: name, context: name, stance: 'unsupported')
        end
      end
      claims
    end

    def self.mentions(source)
      words, spans = [], []
      source.scan(/[\p{L}\p{M}\d]+/) do |word|
        spans << Regexp.last_match.offset(0)
        words << I18n.transliterate(word).downcase
      end
      finish = 0
      words.each_index.filter_map do |index|
        next if index < finish

        match = NAMES[words[index]]&.find { |phrase| words[index, phrase.length] == phrase }
        next unless match

        finish = index + match.length
        start = spans[index].first
        [start, source[start...spans[finish - 1].last]]
      end
    end

    def self.covers?(claim, field, offset, name)
      return false unless claim.field == field && claim.dimension != 'remote_service'
      return false unless offset.between?(claim.offset, claim.offset + claim.context.size - name.size)

      # Historical or third-party context cannot exempt a second destination.
      return false if NON_COMMERCIAL.include?(claim.stance) && !mentions(claim.context).one?

      if claim.candidate
        start = claim.offset + claim.context.rindex(claim.candidate)
        return offset.between?(start, start + claim.candidate.size - name.size)
      end

      # No blanket exemption for multiple places in opaque wording.
      mentions(claim.context).one?
    end
    private_class_method :covers?, :mentions
  end
end
