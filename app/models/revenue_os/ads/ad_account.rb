module RevenueOS
  module Ads
    class AdAccount < ActiveRecord::Base
      self.table_name = 'revenue_os_ad_accounts'

      PLATFORMS = %w[meta google tiktok linkedin].freeze
      STATUSES = %w[disconnected connected paused revoked].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      has_many :ad_campaigns, class_name: 'RevenueOS::Ads::AdCampaign',
               foreign_key: :ad_account_id, dependent: :restrict_with_error, inverse_of: :ad_account

      validates :platform, presence: true, inclusion: { in: PLATFORMS }
      validates :external_account_id, presence: true, length: { maximum: 120 },
                                      uniqueness: { scope: [:business_id, :platform] }
      validates :account_name, presence: true, length: { maximum: 150 }
      validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
      validates :status, presence: true, inclusion: { in: STATUSES }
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
