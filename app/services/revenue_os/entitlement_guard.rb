module RevenueOS
  class EntitlementGuard
    class LimitExceededError < StandardError; end
    class SubscriptionInactiveError < StandardError; end

    def initialize(account)
      @account = account
    end

    def subscription
      @subscription ||= @account&.current_subscription
    end

    def entitled?(now: Time.current)
      return false unless @account&.operational?

      sub = subscription
      sub.present? && sub.entitled?(now)
    end

    def feature_enabled?(feature_key, now: Time.current)
      return false unless entitled?(now: now)

      key = feature_key.to_s
      return false if key.empty?
      return false unless Array(subscription.plan_version&.feature_keys).include?(key)

      RevenueOS::Feature.active.exists?(key: key)
    end

    def can_create_workspace?(now: Time.current)
      return false unless entitled?(now: now)

      limit = subscription.plan_version&.business_limit
      limit.nil? || @account.businesses.count < limit
    end

    def remaining_workspaces(now: Time.current)
      return 0 unless entitled?(now: now)

      limit = subscription.plan_version&.business_limit
      return nil if limit.nil?

      [limit - @account.businesses.count, 0].max
    end
  end
end
