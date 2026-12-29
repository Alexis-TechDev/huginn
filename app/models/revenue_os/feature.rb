module RevenueOS
  class Feature < ActiveRecord::Base
    self.table_name = 'revenue_os_features'

    KEY_FORMAT = /\A[a-z][a-z0-9_]{1,63}\z/.freeze

    scope :active, -> { where(active: true) }

    validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
    validates :name, presence: true, length: { maximum: 150 }
    validates :category, presence: true, length: { maximum: 100 }
  end
end
