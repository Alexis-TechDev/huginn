module RevenueOS
  class AuditEvent < ActiveRecord::Base
    self.table_name = 'platform_audit_events'

    SENSITIVE_KEY_PATTERN = /token|password|secret/i.freeze

    belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', optional: true
    belongs_to :business, class_name: 'LeadIntelligence::Business', optional: true
    belongs_to :actor_user, class_name: 'User', optional: true

    validates :action, presence: true, length: { maximum: 150 }

    before_destroy do
      raise ActiveRecord::ReadOnlyRecord, 'RevenueOS::AuditEvent is append-only and cannot be destroyed'
    end

    def readonly?
      persisted?
    end

    def self.record!(action:, actor: nil, account: nil, business: nil, target: nil, metadata: {}, ip_address: nil)
      create!(
        action: action.to_s.strip,
        actor_user: actor,
        customer_account: account,
        business: business,
        target_type: target&.class&.name,
        target_id: target&.id,
        metadata: sanitize_metadata(metadata),
        ip_address: ip_address.presence&.to_s,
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
