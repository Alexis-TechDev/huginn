module RevenueOS
  module AI
    class TaskRun < ActiveRecord::Base
      self.table_name = 'ai_task_runs'

      STATUSES = %w[awaiting_approval approved rejected failed].freeze
      AUTONOMY_LEVELS = %w[A0 A1 A2 A3 A4 A5].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :ai_worker_role, class_name: 'RevenueOS::AI::WorkerRole', inverse_of: :task_runs
      belongs_to :requested_by_user, class_name: 'User'
      belongs_to :approved_by_user, class_name: 'User', optional: true

      validates :task_type, presence: true, length: { maximum: 100 }
      validates :status, inclusion: { in: STATUSES }
      validates :autonomy_level_snapshot, inclusion: { in: AUTONOMY_LEVELS }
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
