module RevenueOS
  module Sales
    class Proposal < ActiveRecord::Base
      self.table_name = 'revenue_os_proposals'

      STATUSES = %w[draft ready accepted declined expired].freeze
      TERMINAL_STATUSES = %w[accepted declined expired].freeze
      DECIDED_STATUSES = %w[accepted declined].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :deal, class_name: 'RevenueOS::Sales::Deal'
      belongs_to :created_by_user, class_name: 'User'

      validates :title, presence: true, length: { maximum: 200 }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :total_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validates :status, inclusion: { in: STATUSES }
      validate :line_items_must_be_hash_array
      validate :tenant_consistency

      private

      def line_items_must_be_hash_array
        unless line_items.is_a?(Array) && line_items.all? { |item| item.is_a?(Hash) }
          errors.add(:line_items, 'must be an array of line item objects')
        end
      end

      def tenant_consistency
        return if deal_id.nil?

        target_deal = deal || RevenueOS::Sales::Deal.find_by(id: deal_id)
        if target_deal.nil? || target_deal.customer_account_id != customer_account_id || target_deal.business_id != business_id
          errors.add(:deal, 'must match customer_account and business')
        end
      end
    end
  end
end
