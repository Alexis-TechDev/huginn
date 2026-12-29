module RevenueOS
  class PlanVersion < ActiveRecord::Base
    self.table_name = 'plan_versions'

    IMMUTABLE_ATTRIBUTES = %w[
      subscription_plan_id
      version_number
      currency
      monthly_price_minor
      annual_price_minor
      business_limit
      human_limit
      ai_credits_monthly
      discovery_monthly
      storage_mb
      feature_keys
    ].freeze

    belongs_to :subscription_plan, class_name: 'RevenueOS::SubscriptionPlan', inverse_of: :plan_versions
    has_many :account_subscriptions, class_name: 'RevenueOS::AccountSubscription',
             foreign_key: :plan_version_id, dependent: :restrict_with_error, inverse_of: :plan_version

    scope :published, -> { where(published: true) }

    validates :version_number, presence: true, numericality: { only_integer: true, greater_than: 0 },
                               uniqueness: { scope: :subscription_plan_id }
    validates :currency, presence: true, format: { with: /\A[A-Z]{3}\z/ }
    validates :monthly_price_minor, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :annual_price_minor, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validates :business_limit, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
    validates :human_limit, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
    validates :ai_credits_monthly, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validates :discovery_monthly, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validates :storage_mb, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
    validate :feature_keys_must_be_registered_and_active
    validate :immutable_once_published, on: :update

    private

    def feature_keys_must_be_registered_and_active
      unless feature_keys.is_a?(Array) && feature_keys.all? { |k| k.is_a?(String) && k.present? }
        errors.add(:feature_keys, 'must be an array of registered feature keys')
        return
      end

      normalized = feature_keys.uniq
      return if normalized.empty?

      active_keys = RevenueOS::Feature.active.where(key: normalized).pluck(:key)
      missing = normalized - active_keys
      if missing.any?
        errors.add(:feature_keys, "contains unregistered or inactive features: #{missing.join(', ')}")
      end
    end

    def immutable_once_published
      return unless published_in_database

      if published_changed? && !published
        errors.add(:published, 'cannot be reverted once published')
      end

      mutated = IMMUTABLE_ATTRIBUTES.select { |attr| will_save_change_to_attribute?(attr) }
      if mutated.any?
        errors.add(:base, "Published plan version is immutable (attempted to change: #{mutated.join(', ')})")
      end
    end
  end
end
