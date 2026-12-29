module RevenueOS
  module Success
    class ExpansionSignal < ActiveRecord::Base
      self.table_name = 'revenue_os_expansion_signals'

      SIGNAL_TYPES = %w[upsell referral cross_sell].freeze
      STATUSES = %w[open converted dismissed].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :renewal, class_name: 'RevenueOS::Success::Renewal', optional: true
      belongs_to :opportunity, class_name: 'RevenueOS::Discovery::Opportunity', optional: true
      belongs_to :created_by_user, class_name: 'User'

      validates :signal_type, presence: true, inclusion: { in: SIGNAL_TYPES }
      validates :title, presence: true, length: { maximum: 200 }
      validates :signal_text, presence: true
      validates :estimated_value_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :tenant_consistency

      private

      def tenant_consistency
        return if customer_account_id.nil? || business_id.nil?

        target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
        if target_biz.nil? || target_biz.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end

        if renewal_id.present?
          target_ren = renewal || RevenueOS::Success::Renewal.find_by(id: renewal_id)
          if target_ren.nil? || target_ren.customer_account_id != customer_account_id || target_ren.business_id != business_id
            errors.add(:renewal, 'must belong to the same customer account and workspace')
          end
        end

        if opportunity_id.present?
          target_opp = opportunity || RevenueOS::Discovery::Opportunity.find_by(id: opportunity_id)
          if target_opp.nil? || target_opp.customer_account_id != customer_account_id || target_opp.business_id != business_id
            errors.add(:opportunity, 'must belong to the same customer account and workspace')
          end
        end
      end
    end
  end
end
