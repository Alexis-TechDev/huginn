require 'digest'
require 'securerandom'

module RevenueOS
  module Ecosystem
    class ApiKeyService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      KEY_PREFIX = 'dfs_ros_'.freeze

      def self.issue!(actor:, account:, business:, name:, scopes:, expires_at: nil, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to issue API keys'
        end

        parsed_expiry = if expires_at.present?
                          expires_at.is_a?(Time) || expires_at.is_a?(ActiveSupport::TimeWithZone) ? expires_at : Time.zone.parse(expires_at.to_s)
                        end
        raise ArgumentError, 'expires_at must be a valid datetime' if expires_at.present? && parsed_expiry.nil?

        plaintext_key = "#{KEY_PREFIX}#{SecureRandom.hex(24)}"
        key_prefix = plaintext_key[0, 16]
        token_digest = Digest::SHA256.hexdigest(plaintext_key)
        clean_scopes = Array(scopes).map { |s| s.to_s.strip }.reject(&:empty?).uniq

        ActiveRecord::Base.transaction do
          api_key = RevenueOS::Ecosystem::ApiKey.create!(
            customer_account: ctx.account,
            business: ctx.business,
            created_by_user: actor,
            name: name.to_s.strip,
            key_prefix: key_prefix,
            token_digest: token_digest,
            scopes: clean_scopes,
            status: 'active',
            expires_at: parsed_expiry
          )

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.api_key_issued',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: api_key,
            metadata: {
              name: api_key.name,
              key_prefix: api_key.key_prefix,
              scopes: api_key.scopes,
              expires_at: api_key.expires_at&.iso8601
            },
            ip_address: ip_address
          )

          { api_key: api_key, plaintext_key: plaintext_key }
        end
      end

      def self.revoke!(actor:, account:, api_key:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to revoke API keys'
        end

        unless api_key.is_a?(RevenueOS::Ecosystem::ApiKey) && api_key.persisted?
          raise ArgumentError, 'api_key must be a persisted ApiKey'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Ecosystem::ApiKey.lock('FOR UPDATE').find(api_key.id)
          unless locked.customer_account_id == ctx.account.id
            raise AuthorizationError, 'API key does not belong to this account'
          end

          unless locked.status == 'active'
            raise InvalidStateError, "API key is already #{locked.status}"
          end

          locked.update!(status: 'revoked', revoked_at: Time.current)

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.api_key_revoked',
            actor: actor,
            account: ctx.account,
            business: locked.business,
            target: locked,
            metadata: {
              name: locked.name,
              key_prefix: locked.key_prefix
            },
            ip_address: ip_address
          )

          locked
        end
      end
    end
  end
end
