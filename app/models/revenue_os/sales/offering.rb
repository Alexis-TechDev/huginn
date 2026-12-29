module RevenueOS
  module Sales
    class Offering < ActiveRecord::Base
      self.table_name = 'revenue_os_offerings'

      CATEGORIES = %w[service product property retainer package].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'

      scope :active, -> { where(active: true) }

      validates :sku_code, presence: true, length: { maximum: 64 }, uniqueness: { scope: :business_id }
      validates :name, presence: true, length: { maximum: 150 }
      validates :category, inclusion: { in: CATEGORIES }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :unit_price_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validate :business_belongs_to_customer_account

      private

      def business_belongs_to_customer_account
        return if business_id.nil? || customer_account_id.nil?

        target = business || LeadIntelligence::Business.find_by(id: business_id)
        if target.nil? || target.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end
      end
    end
  end
end
