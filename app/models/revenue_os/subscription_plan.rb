module RevenueOS
  class SubscriptionPlan < ActiveRecord::Base
    self.table_name = 'subscription_plans'

    CODE_FORMAT = /\A[a-z0-9](?:[a-z0-9_-]{0,61}[a-z0-9])?\z/.freeze

    has_many :plan_versions, class_name: 'RevenueOS::PlanVersion',
             foreign_key: :subscription_plan_id, dependent: :restrict_with_error, inverse_of: :subscription_plan

    scope :active, -> { where(active: true) }

    validates :code, presence: true, uniqueness: true, format: { with: CODE_FORMAT }
    validates :name, presence: true, length: { maximum: 150 }
  end
end
