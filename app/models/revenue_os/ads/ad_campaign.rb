module RevenueOS
  module Ads
    class AdCampaign < ActiveRecord::Base
      self.table_name = 'revenue_os_ad_campaigns'

      OBJECTIVES = %w[leads traffic conversions awareness].freeze
      STATUSES = %w[draft active paused completed].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :ad_account, class_name: 'RevenueOS::Ads::AdAccount', inverse_of: :ad_campaigns
      belongs_to :budget_allocation, class_name: 'RevenueOS::Finance::BudgetAllocation'
      belongs_to :budget_reservation, class_name: 'RevenueOS::Finance::BudgetReservation', optional: true
      belongs_to :marketing_campaign, class_name: 'RevenueOS::Marketing::Campaign', optional: true
      belongs_to :created_by_user, class_name: 'User'

      validates :name, presence: true, length: { maximum: 200 }
      validates :objective, presence: true, inclusion: { in: OBJECTIVES }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :total_budget_minor, presence: true, numericality: { only_integer: true, greater_than: 0 }
      validates :daily_cap_minor, presence: true, numericality: { only_integer: true, greater_than: 0 }
      validates :spent_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :daily_cap_within_total_budget
      validate :tenant_consistency

      private

      def daily_cap_within_total_budget
        return if daily_cap_minor.nil? || total_budget_minor.nil?

        if daily_cap_minor > total_budget_minor
          errors.add(:daily_cap_minor, 'must be less than or equal to total_budget_minor')
        end
      end

      def tenant_consistency
        return if customer_account_id.nil? || business_id.nil?

        target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
        if target_biz.nil? || target_biz.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end

        if ad_account_id.present?
          target_acc = ad_account || RevenueOS::Ads::AdAccount.find_by(id: ad_account_id)
          if target_acc.nil? || target_acc.customer_account_id != customer_account_id || target_acc.business_id != business_id
            errors.add(:ad_account, 'must belong to the same customer account and workspace')
          end
        end

        if budget_allocation_id.present?
          target_budget = budget_allocation || RevenueOS::Finance::BudgetAllocation.find_by(id: budget_allocation_id)
          if target_budget.nil? || target_budget.customer_account_id != customer_account_id ||
             (target_budget.business_id.present? && target_budget.business_id != business_id)
            errors.add(:budget_allocation, 'must belong to the same customer account and workspace')
          end
        end

        if marketing_campaign_id.present?
          target_mc = marketing_campaign || RevenueOS::Marketing::Campaign.find_by(id: marketing_campaign_id)
          if target_mc.nil? || target_mc.customer_account_id != customer_account_id || target_mc.business_id != business_id
            errors.add(:marketing_campaign, 'must belong to the same customer account and workspace')
          end
        end

        if budget_reservation_id.present?
          target_res = budget_reservation || RevenueOS::Finance::BudgetReservation.find_by(id: budget_reservation_id)
          if target_res.nil? || target_res.customer_account_id != customer_account_id || target_res.budget_allocation_id != budget_allocation_id
            errors.add(:budget_reservation, 'must match the campaign customer account and budget allocation')
          end
        end
      end
    end
  end
end
