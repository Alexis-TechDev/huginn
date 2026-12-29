module RevenueOS
  module Marketing
    class Campaign < ActiveRecord::Base
      self.table_name = 'revenue_os_campaigns'

      CHANNELS = %w[organic_search social email referral partner paid_ads event].freeze
      OBJECTIVES = %w[lead_generation awareness consultation_bookings product_launch retention].freeze
      STATUSES = %w[draft active paused completed].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'
      has_many :funnels, class_name: 'RevenueOS::Marketing::Funnel',
               foreign_key: :campaign_id, dependent: :nullify, inverse_of: :campaign

      validates :name, presence: true, length: { maximum: 150 }
      validates :channel, inclusion: { in: CHANNELS }
      validates :objective, inclusion: { in: OBJECTIVES }
      validates :status, inclusion: { in: STATUSES }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :budget_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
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
