module RevenueOS
  module PlatformAdmin
    class AuditEntry < ActiveRecord::Base
      self.table_name = 'platform_admin_audit_events'

      SENSITIVE_KEY_PATTERN = /secret|token|password|totp|recovery|otp|encrypted|code/i.freeze

      belongs_to :actor_user, class_name: 'User'
      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', optional: true

      validates :event_type, presence: true, length: { maximum: 150 }

      before_destroy do
        raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::PlatformAdmin::AuditEntry is append-only and cannot be destroyed'
      end

      def readonly?
        persisted?
      end

      def self.record!(event_type:, actor:, customer_account: nil, target: nil, metadata: {})
        create!(
          event_type: event_type.to_s.strip,
          actor_user: actor,
          customer_account: customer_account,
          target_type: target&.class&.name,
          target_id: target&.id,
          metadata: sanitize_metadata(metadata),
          created_at: Time.current
        )
      end

      def self.sanitize_metadata(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), out|
            key_str = k.to_s
            next if SENSITIVE_KEY_PATTERN.match?(key_str)

            out[key_str] = sanitize_metadata(v)
          end
        when Array
          value.map { |item| sanitize_metadata(item) }
        else
          value
        end
      end
    end
  end
end
