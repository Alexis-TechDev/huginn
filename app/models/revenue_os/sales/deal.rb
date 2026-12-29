module RevenueOS
  module Sales
    class Deal < ActiveRecord::Base
      self.table_name = 'revenue_os_deals'

      STAGES = %w[discovery proposal negotiation won lost].freeze
      CLOSED_STAGES = %w[won lost].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :opportunity, class_name: 'RevenueOS::Discovery::Opportunity', optional: true
      belongs_to :owner_user, class_name: 'User'
      has_many :engagement_notes, class_name: 'RevenueOS::Sales::EngagementNote',
               foreign_key: :deal_id, dependent: :restrict_with_error, inverse_of: :deal

      validates :title, presence: true, length: { maximum: 200 }
      validates :stage, inclusion: { in: STAGES }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :value_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validate :tenant_consistency

      private

      def tenant_consistency
        if business_id.present? && customer_account_id.present?
          target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
          if target_biz.nil? || target_biz.customer_account_id != customer_account_id
            errors.add(:business, 'must belong to the same customer account')
          end
        end

        if opportunity_id.present?
          target_opp = opportunity || RevenueOS::Discovery::Opportunity.find_by(id: opportunity_id)
          if target_opp.nil? || target_opp.business_id != business_id || target_opp.customer_account_id != customer_account_id
            errors.add(:opportunity, 'must belong to the same business workspace and customer account')
          end
        end
      end
    end
  end
end
