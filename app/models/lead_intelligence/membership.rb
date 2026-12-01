module LeadIntelligence
  class Membership < ActiveRecord::Base
    self.table_name = 'lead_intelligence_memberships'

    ROLES = %w[owner admin member].freeze

    belongs_to :user
    belongs_to :business, class_name: 'LeadIntelligence::Business'

    validates :role, inclusion: { in: ROLES }
    validates :user_id, uniqueness: { scope: :business_id }

    def can_manage_sources?
      %w[owner admin].include?(role)
    end
  end
end
