module LeadIntelligence
  class Business < ActiveRecord::Base
    self.table_name = 'lead_intelligence_businesses'

    KEYS = %w[devforge properties].freeze

    has_many :memberships, class_name: 'LeadIntelligence::Membership', dependent: :destroy
    has_many :users, through: :memberships
    has_one :geographic_policy, class_name: 'LeadIntelligence::GeographicPolicy', dependent: :destroy

    validates :key, format: { with: /\A(?:devforge|properties|client_[0-9a-f]{16})\z/ }, uniqueness: true
    validates :name, :category, presence: true
    validates :name, :category, length: { maximum: 150 }
    validates :services, :search_keywords, length: { maximum: 2000 }, if: :client_profile?
    validate :check_search_terms, if: :client_profile?

    def client_profile?
      key.to_s.start_with?('client_')
    end

    def search_terms
      [services, search_keywords].join("\n").split(/[,\n]/).map(&:squish).reject(&:empty?).uniq
    end

    private def check_search_terms
      terms = search_terms
      if terms.empty? || terms.size > 50 || terms.any? { |term| term.length > 100 }
        errors.add(:base, 'Enter 1 to 50 services or keywords, each up to 100 characters.')
      end
    end

    def self.for_key(key)
      find_by!(key: key)
    end
  end
end
