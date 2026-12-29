module RevenueOS
  module Success
    class Renewal < ActiveRecord::Base
      self.table_name = 'revenue_os_renewals'

      STATUSES = %w[active at_risk renewed churned].freeze
      TERMINAL_STATUSES = %w[renewed churned].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :deal, class_name: 'RevenueOS::Sales::Deal'
      belongs_to :owner_user, class_name: 'User'

      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :contract_value_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :health_score, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
      validates :renewal_date, presence: true
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :tenant_consistency
      validate :deal_must_be_won, on: :create

      private

      def tenant_consistency
        return if customer_account_id.nil? || business_id.nil?

        target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
        if target_biz.nil? || target_biz.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end

        if deal_id.present?
          target_deal = deal || RevenueOS::Sales::Deal.find_by(id: deal_id)
          if target_deal.nil? || target_deal.customer_account_id != customer_account_id || target_deal.business_id != business_id
            errors.add(:deal, 'must belong to the same customer account and workspace')
          end
        end
      end

      def deal_must_be_won
        return if deal_id.nil?

        target_deal = deal || RevenueOS::Sales::Deal.find_by(id: deal_id)
        if target_deal.present? && target_deal.stage != 'won'
          errors.add(:deal, 'must be in won stage to create a renewal')
        end
      end
    end
  end
end
