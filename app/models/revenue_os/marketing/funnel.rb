module RevenueOS
  module Marketing
    class Funnel < ActiveRecord::Base
      self.table_name = 'revenue_os_funnels'

      SLUG_FORMAT = /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/.freeze
      FUNNEL_TYPES = %w[landing_page lead_magnet webinar consultation_booking].freeze
      STATUSES = %w[draft published archived].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :campaign, class_name: 'RevenueOS::Marketing::Campaign', optional: true, inverse_of: :funnels
      belongs_to :created_by_user, class_name: 'User'
      has_many :inbound_submissions, class_name: 'RevenueOS::Marketing::InboundSubmission',
               foreign_key: :funnel_id, dependent: :restrict_with_error, inverse_of: :funnel

      validates :slug, presence: true, format: { with: SLUG_FORMAT }, uniqueness: { scope: :business_id }
      validates :name, presence: true, length: { maximum: 150 }
      validates :funnel_type, inclusion: { in: FUNNEL_TYPES }
      validates :headline, presence: true, length: { maximum: 200 }
      validates :cta_text, presence: true, length: { maximum: 100 }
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
