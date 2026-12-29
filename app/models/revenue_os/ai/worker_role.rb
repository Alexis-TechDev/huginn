module RevenueOS
  module AI
    class WorkerRole < ActiveRecord::Base
      self.table_name = 'ai_worker_roles'

      KEY_FORMAT = /\A[a-z][a-z0-9_]{1,63}\z/.freeze
      MIN_AUTONOMY_LEVELS = %w[A1 A2 A3 A4 A5].freeze

      has_many :task_runs, class_name: 'RevenueOS::AI::TaskRun',
               foreign_key: :ai_worker_role_id, dependent: :restrict_with_error, inverse_of: :ai_worker_role

      scope :active, -> { where(active: true) }

      validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
      validates :name, presence: true, length: { maximum: 150 }
      validates :department, presence: true, length: { maximum: 100 }
      validates :min_autonomy_level, inclusion: { in: MIN_AUTONOMY_LEVELS }
    end
  end
end
