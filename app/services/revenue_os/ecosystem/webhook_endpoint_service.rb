require 'digest'
require 'securerandom'

module RevenueOS
  module Ecosystem
    class WebhookEndpointService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      SECRET_PREFIX = 'whsec_dfs_'.freeze

      def self.register!(actor:, account:, business:, url:, events:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to register webhook endpoints'
        end

        signing_secret = "#{SECRET_PREFIX}#{SecureRandom.hex(24)}"
        signing_secret_prefix = signing_secret[0, 16]
        signing_secret_digest = Digest::SHA256.hexdigest(signing_secret)
        clean_events = Array(events).map { |e| e.to_s.strip }.reject(&:empty?).uniq

        ActiveRecord::Base.transaction do
          endpoint = RevenueOS::Ecosystem::WebhookEndpoint.create!(
            customer_account: ctx.account,
            business: ctx.business,
            created_by_user: actor,
            url: url.to_s.strip,
            signing_secret_prefix: signing_secret_prefix,
            signing_secret_digest: signing_secret_digest,
            events: clean_events,
            status: 'active'
          )

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.webhook_registered',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: endpoint,
            metadata: {
              url: endpoint.url,
              events: endpoint.events,
              status: endpoint.status
            },
            ip_address: ip_address
          )

          { webhook_endpoint: endpoint, signing_secret: signing_secret }
        end
      end

      def self.update_status!(actor:, account:, webhook_endpoint:, status:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to update webhook endpoint status'
        end

        unless webhook_endpoint.is_a?(RevenueOS::Ecosystem::WebhookEndpoint) && webhook_endpoint.persisted?
          raise ArgumentError, 'webhook_endpoint must be a persisted WebhookEndpoint'
        end

        new_status = status.to_s
        unless RevenueOS::Ecosystem::WebhookEndpoint::STATUSES.include?(new_status)
          raise ArgumentError, "Unsupported webhook endpoint status: #{new_status}"
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Ecosystem::WebhookEndpoint.lock('FOR UPDATE').find(webhook_endpoint.id)
          unless locked.customer_account_id == ctx.account.id
            raise AuthorizationError, 'Webhook endpoint does not belong to this account'
          end

          if locked.status == 'revoked'
            raise InvalidStateError, 'Revoked webhook endpoints cannot be modified'
          end

          previous_status = locked.status
          attrs = { status: new_status }
          attrs[:revoked_at] = Time.current if new_status == 'revoked'
          locked.update!(attrs)

          RevenueOS::AuditEvent.record!(
            action: 'ecosystem.webhook_status_updated',
            actor: actor,
            account: ctx.account,
            business: locked.business,
            target: locked,
            metadata: {
              previous_status: previous_status,
              status: locked.status
            },
            ip_address: ip_address
          )

          locked
        end
      end
    end
  end
end
