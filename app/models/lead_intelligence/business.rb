module LeadIntelligence
  class Business < ActiveRecord::Base
    self.table_name = 'lead_intelligence_businesses'

    KEYS = %w[devforge properties].freeze

    has_many :memberships, class_name: 'LeadIntelligence::Membership', dependent: :destroy
    has_many :users, through: :memberships

    validates :key, inclusion: { in: KEYS }, uniqueness: true
    validates :name, :category, presence: true

    def self.for_key(key)
      find_by!(key: key)
    end
  end
end
