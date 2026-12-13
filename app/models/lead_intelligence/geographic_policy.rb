module LeadIntelligence
  class GeographicPolicy < ActiveRecord::Base
    self.table_name = 'lead_intelligence_geographic_policies'

    class Invalid < StandardError; end
    class Event < ActiveRecord::Base
      self.table_name = 'lead_intelligence_geographic_policy_events'
    end

    COVERAGES = %w[selected nationwide international global remote].freeze
    PRIORITIES = %w[primary secondary excluded].freeze
    REMOTE_SCOPES = %w[disabled markets worldwide countries].freeze
    MAX_TARGETS = 20
    RADIUS = (1..250).freeze

    belongs_to :business, class_name: 'LeadIntelligence::Business'
    has_many :events, class_name: 'LeadIntelligence::GeographicPolicy::Event', foreign_key: :policy_id, dependent: :destroy

    def self.default_for(key, lookup: GeographicLookup.new)
      selected = case key
                 when 'devforge' then [%w[ng primary]]
                 when 'properties' then [%w[ng-rivers primary], %w[ng-rivers-port-harcourt primary]]
                 else []
                 end
      {
        'coverage' => key == 'devforge' ? 'international' : 'selected',
        'matching' => 'strict',
        'remote_services' => key == 'devforge',
        'remote_scope' => key == 'devforge' ? 'worldwide' : 'disabled',
        'remote_countries' => [],
        'targets' => selected.map { |id, priority| {'place' => lookup.find("offline:#{id}"), 'priority' => priority, 'shape' => 'boundary', 'radius_km' => nil} }
      }
    end

    def self.normalize(input, lookup: GeographicLookup.new)
      unless input.is_a?(Hash) && (input.keys - %w[coverage matching remote_services remote_scope remote_countries targets revision]).empty? &&
          COVERAGES.include?(input['coverage']) && %w[strict flexible].include?(input['matching']) &&
          [true, false].include?(input['remote_services']) && input['targets'].is_a?(Array) &&
          input['targets'].size <= MAX_TARGETS
        raise Invalid, 'Check the geographic settings and target limit.'
      end

      targets = input['targets'].map { |target| normalize_target(target, lookup) }
      ids = targets.pluck('place').pluck('id')
      raise Invalid, 'Choose one priority per location.' unless ids.uniq == ids

      included = targets.reject { |target| target['priority'] == 'excluded' }
      scope = remote_scope(input)
      countries = input.fetch('remote_countries', [])
      unless REMOTE_SCOPES.include?(scope) && input['remote_services'] == (scope != 'disabled') &&
          countries.is_a?(Array) && countries.size <= MAX_TARGETS && countries.uniq == countries &&
          (scope == 'countries' ? countries.any? : countries.empty?) &&
          countries.all? { |id| id.is_a?(String) && lookup.find(id)&.fetch('kind') == 'country' }
        raise Invalid, 'Choose a remote delivery scope and select catalogue countries for country-only delivery.'
      end
      if input['coverage'] == 'nationwide'
        countries = included.select { |target| target['place']['kind'] == 'country' }
        country = countries.first if countries.one?
        within_country = country && included.all? do |target|
          target == country || target['place']['parents'].include?(country['place']['id'])
        end
        unless within_country && country['shape'] == 'boundary' && country['place']['provenance'] == 'offline_catalogue'
          raise Invalid, 'Nationwide coverage needs one catalogue country and targets within it.'
        end
      elsif %w[selected international].include?(input['coverage']) && included.empty?
        raise Invalid, 'Add a primary or secondary location for this coverage.'
      end

      input.slice('coverage', 'matching', 'remote_services').merge(
        'targets' => targets, 'remote_scope' => scope, 'remote_countries' => countries.sort)
    end

    def self.remote_scope(settings)
      settings.fetch('remote_scope') { settings['remote_services'] == true ? 'markets' : 'disabled' }
    end

    def self.with_remote_defaults(settings)
      settings.merge('remote_scope' => remote_scope(settings), 'remote_countries' => settings.fetch('remote_countries', []))
    end

    def self.normalize_target(target, lookup)
      unless target.is_a?(Hash) && (target.keys - %w[id manual priority shape radius_km]).empty? &&
          PRIORITIES.include?(target['priority']) && %w[boundary radius].include?(target['shape'])
        raise Invalid, 'Choose a location, priority and targeting rule.'
      end

      place = target.key?('manual') ? manual_place(target['manual']) : lookup.find(target['id'])
      raise Invalid, 'Choose an available catalogue location or enter a manual area.' unless place
      raise Invalid, 'Choose either a catalogue location or a manual area.' if target.key?('manual') && target.key?('id')

      radius = target['radius_km']
      if target['shape'] == 'radius'
        unless radius.is_a?(Integer) && RADIUS.cover?(radius) &&
            lookup.reference_points.any? { |point| point['id'] == place['id'] }
          raise Invalid, 'Choose a catalogue reference point and a radius from 1 to 250 km.'
        end
      elsif !radius.nil?
        raise Invalid, 'Radius applies only to a radius rule.'
      end

      target.slice('priority', 'shape', 'radius_km').merge('place' => place)
    end
    private_class_method :normalize_target

    def self.manual_place(manual)
      unless manual.is_a?(Hash) && manual.keys.sort == %w[context kind name] && GeographicLookup::KINDS.include?(manual['kind']) &&
          %w[name context].all? { |key| manual[key].is_a?(String) && manual[key].squish.present? && manual[key].bytesize <= 120 }
        raise Invalid, 'A manual area needs a place name, type and geographic context.'
      end

      name, context, kind = manual.values_at('name', 'context', 'kind')
      name, context = name.squish, context.squish
      unless [name, context].all? { |value| value.match?(/\A(?=.*\p{L})[\p{L}\p{M}\p{N} .,'’()\/-]+\z/) }
        raise Invalid, 'Enter geographic names, without coordinates or links.'
      end

      id = Digest::SHA256.hexdigest([name, context, kind].join("\0").downcase)
      {'id' => "manual:#{id}", 'name' => name, 'label' => "#{name}, #{context}", 'kind' => kind,
       'context' => context, 'parents' => [], 'provenance' => 'manual'}
    end
    private_class_method :manual_place

    # Evaluates an already resolved administrative reference. Prospect qualification
    # and radius evaluation against prospect evidence belong to Phase 4B.3B.
    def self.boundary_priority(settings, place)
      ids = [place.fetch('id'), *place.fetch('parents')]
      priorities = settings.fetch('targets').filter_map do |target|
        target['priority'] if target['shape'] == 'boundary' && ids.include?(target['place']['id'])
      end
      %w[excluded primary secondary].find { |priority| priorities.include?(priority) }
    end
  end
end
