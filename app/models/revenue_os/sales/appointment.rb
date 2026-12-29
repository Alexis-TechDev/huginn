module RevenueOS
  module Sales
    class Appointment < ActiveRecord::Base
      self.table_name = 'revenue_os_appointments'

      APPOINTMENT_TYPES = %w[inspection consultation demo follow_up].freeze
      STATUSES = %w[scheduled completed cancelled no_show].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :deal, class_name: 'RevenueOS::Sales::Deal', optional: true
      belongs_to :assigned_user, class_name: 'User'

      validates :title, presence: true, length: { maximum: 200 }
      validates :appointment_type, inclusion: { in: APPOINTMENT_TYPES }
      validates :scheduled_at, presence: true
      validates :duration_minutes, presence: true,
                                   numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 480 }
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

        if deal_id.present?
          target_deal = deal || RevenueOS::Sales::Deal.find_by(id: deal_id)
          if target_deal.nil? || target_deal.business_id != business_id || target_deal.customer_account_id != customer_account_id
            errors.add(:deal, 'must belong to the same business workspace and customer account')
          end
        end
      end
    end
  end
end
