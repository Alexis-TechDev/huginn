module LeadIntelligence
  class Business < ActiveRecord::Base
    self.table_name = 'lead_intelligence_businesses'

    KEYS = %w[devforge properties].freeze
    KEY_FORMAT = /\A[a-z0-9](?:[a-z0-9_-]{0,61}[a-z0-9])?\z/.freeze

    belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', optional: true, inverse_of: :businesses
    has_many :memberships, class_name: 'LeadIntelligence::Membership', dependent: :destroy
    has_many :users, through: :memberships
    has_many :workspace_invitations, class_name: 'RevenueOS::WorkspaceInvitation', dependent: :destroy
    has_one :business_brain, class_name: 'RevenueOS::Brain::Profile', foreign_key: :business_id,
            dependent: :destroy, inverse_of: :business
    has_one :geographic_policy, class_name: 'LeadIntelligence::GeographicPolicy', dependent: :destroy

    validates :key, format: { with: KEY_FORMAT }, uniqueness: true
    validates :name, :category, presence: true
    validates :name, :category, length: { maximum: 150 }
    validates :services, :search_keywords, length: { maximum: 2000 }, if: :client_profile?
    validate :check_search_terms, if: :client_profile?
    validate :customer_account_must_exist, if: -> { customer_account_id.present? }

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

    private def customer_account_must_exist
      return if RevenueOS::CustomerAccount.exists?(id: customer_account_id)

      errors.add(:customer_account, 'must exist')
    end

    def self.for_key(key)
      find_by!(key: key)
    end
  end
end
