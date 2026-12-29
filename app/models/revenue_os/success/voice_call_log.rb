module RevenueOS
  module Success
    class VoiceCallLog < ActiveRecord::Base
      self.table_name = 'revenue_os_voice_call_logs'

      DIRECTIONS = %w[inbound outbound_authorized].freeze
      AUTONOMY_LEVELS = %w[A0 A1 A2 A3 A4 A5].freeze
      DISPOSITIONS = %w[completed follow_up_needed escalated_human declined no_answer].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :deal, class_name: 'RevenueOS::Sales::Deal', optional: true
      belongs_to :renewal, class_name: 'RevenueOS::Success::Renewal', optional: true
      belongs_to :created_by_user, class_name: 'User'

      validates :direction, presence: true, inclusion: { in: DIRECTIONS }
      validates :autonomy_level_snapshot, presence: true, inclusion: { in: AUTONOMY_LEVELS }
      validates :duration_seconds, presence: true,
                                   numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 7200 }
      validates :disposition, presence: true, inclusion: { in: DISPOSITIONS }
      validates :transcript_summary, presence: true
      validate :outbound_requires_consent
      validate :tenant_consistency

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::Success::VoiceCallLog is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      private

      def outbound_requires_consent
        if direction == 'outbound_authorized' && consent_recorded != true
          errors.add(:consent_recorded, 'must be true for outbound_authorized calls')
        end
      end

      def tenant_consistency
        return if customer_account_id.nil? || business_id.nil?

        target_biz = business || LeadIntelligence::Business.find_by(id: business_id)
        if target_biz.nil? || target_biz.customer_account_id != customer_account_id
          errors.add(:business, 'must belong to the same customer account')
        end

        if deal_id.present?
          target_deal = deal || RevenueOS::Sales::Deal.find_by(id: deal_id)
          if target_deal.nil? || target_deal.customer_account_id != customer_account_id || target_deal.business_id != business_id
            errors.add(:deal, 'must belong to the same customer account and workspace')
          end
        end

        if renewal_id.present?
          target_ren = renewal || RevenueOS::Success::Renewal.find_by(id: renewal_id)
          if target_ren.nil? || target_ren.customer_account_id != customer_account_id || target_ren.business_id != business_id
            errors.add(:renewal, 'must belong to the same customer account and workspace')
          end
        end
      end
    end
  end
end
