module LeadIntelligence
  module CrmFollowup
    DATE_TIME = /\A(\d{4})-(\d{2})-(\d{2})T([01]\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?/
    LOCAL = /#{DATE_TIME}\z/
    INSTANT = /#{DATE_TIME}(Z|[+-](?:0\d|1[0-4]):[0-5]\d)\z/
    YEARS = 1..9999

    def self.parse(value, zone: nil)
      match = (zone ? LOCAL : INSTANT).match(value) if value.is_a?(String)
      raise ArgumentError unless match && (zone || match[6])

      year, month, day, hour, minute, second = match.captures.first(6).map(&:to_i)
      raise ArgumentError unless YEARS.cover?(year) && Date.valid_date?(year, month, day, Date::GREGORIAN)

      local = Time.utc(year, month, day, hour, minute, second)
      if zone
        periods = zone.tzinfo.periods_for_local(local)
        raise ArgumentError unless periods.one?

        utc = local - periods.first.observed_utc_offset
      else
        offset = match[7]
        raise ArgumentError if offset == '-00:00' || (offset.match?(/\A[+-]14:/) && !offset.end_with?(':00'))

        utc = Time.iso8601(value).utc
      end
      raise ArgumentError unless YEARS.cover?(utc.year)

      utc
    end
  end
end
