module RevenueOS
  module Sales
    class EngagementNote < ActiveRecord::Base
      self.table_name = 'revenue_os_engagement_notes'

      NOTE_TYPES = %w[note call_log draft_email draft_whatsapp meeting_summary].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :deal, class_name: 'RevenueOS::Sales::Deal', inverse_of: :engagement_notes
      belongs_to :author_user, class_name: 'User'

      validates :note_type, inclusion: { in: NOTE_TYPES }
      validates :body, presence: true
      validate :tenant_consistency

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Sales::EngagementNote is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      private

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
