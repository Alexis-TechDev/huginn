module RevenueOS
  module Marketing
    class ContentAsset < ActiveRecord::Base
      self.table_name = 'revenue_os_content_assets'

      CONTENT_TYPES = %w[social_post blog_article email_copy ad_copy landing_copy video_script].freeze
      CHANNELS = %w[linkedin instagram x blog email youtube landing_page].freeze
      STATUSES = %w[draft approved scheduled archived].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :campaign, class_name: 'RevenueOS::Marketing::Campaign', optional: true
      belongs_to :created_by_user, class_name: 'User'
      belongs_to :approved_by_user, class_name: 'User', optional: true

      validates :content_type, inclusion: { in: CONTENT_TYPES }
      validates :channel, inclusion: { in: CHANNELS }
      validates :title, presence: true, length: { maximum: 200 }
      validates :body, presence: true
      validates :status, inclusion: { in: STATUSES }
      validate :tenant_consistency

      private

      def tenant_consistency
        if business_id.present? && customer_account_id.present?
          target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
          if target_biz.nil? || target_biz.customer_account_id != customer_account_id
            errors.add(:business, 'must belong to the same customer account')
          end
        end

        if campaign_id.present?
          target_camp = campaign || RevenueOS::Marketing::Campaign.find_by(id: campaign_id)
          if target_camp.nil? || target_camp.business_id != business_id || target_camp.customer_account_id != customer_account_id
            errors.add(:campaign, 'must belong to the same business workspace and customer account')
          end
        end
      end
    end
  end
end
