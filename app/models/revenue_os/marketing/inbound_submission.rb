module RevenueOS
  module Marketing
    class InboundSubmission < ActiveRecord::Base
      self.table_name = 'revenue_os_inbound_submissions'

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :funnel, class_name: 'RevenueOS::Marketing::Funnel', inverse_of: :inbound_submissions
      belongs_to :opportunity, class_name: 'RevenueOS::Discovery::Opportunity', optional: true

      validates :prospect_name, presence: true, length: { maximum: 150 }
      validates :message, presence: true
      validate :tenant_consistency

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Marketing::InboundSubmission is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      private

      def tenant_consistency
        return if funnel_id.nil?

        target_funnel = funnel || RevenueOS::Marketing::Funnel.find_by(id: funnel_id)
        if target_funnel.nil? || target_funnel.customer_account_id != customer_account_id || target_funnel.business_id != business_id
          errors.add(:funnel, 'must match customer_account and business')
        end
      end
    end
  end
end
