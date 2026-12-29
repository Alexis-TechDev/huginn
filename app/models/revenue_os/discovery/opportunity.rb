module RevenueOS
  module Discovery
    class Opportunity < ActiveRecord::Base
      self.table_name = 'revenue_os_opportunities'

      SOURCE_CHANNELS = %w[manual inbound_form referral social_signal directory partner].freeze
      STATUSES = %w[new qualified disqualified converted].freeze
      MAX_SCORE = 95

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User', optional: true
      belongs_to :reviewed_by_user, class_name: 'User', optional: true

      validates :source_channel, inclusion: { in: SOURCE_CHANNELS }
      validates :title, presence: true, length: { maximum: 200 }
      validates :signal_text, presence: true
      validates :status, inclusion: { in: STATUSES }
      validates :score_total, presence: true,
                              numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_SCORE }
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
