require 'uri'
require 'ipaddr'

module RevenueOS
  module Ecosystem
    class WebhookEndpoint < ActiveRecord::Base
      self.table_name = 'revenue_os_webhook_endpoints'

      STATUSES = %w[active paused revoked].freeze
      SECRET_DIGEST_FORMAT = /\A[0-9a-f]{64}\z/.freeze

      BLOCKED_CIDRS = [
        IPAddr.new('0.0.0.0/8'),
        IPAddr.new('10.0.0.0/8'),
        IPAddr.new('127.0.0.0/8'),
        IPAddr.new('169.254.0.0/16'),
        IPAddr.new('172.16.0.0/12'),
        IPAddr.new('192.168.0.0/16'),
        IPAddr.new('::/128'),
        IPAddr.new('::1/128'),
        IPAddr.new('fc00::/7'),
        IPAddr.new('fe80::/10')
      ].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'

      validates :url, presence: true, length: { maximum: 500 }
      validates :signing_secret_prefix, presence: true, length: { maximum: 32 }
      validates :signing_secret_digest, presence: true, format: { with: SECRET_DIGEST_FORMAT }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :events_must_be_valid
      validate :url_must_be_ssrf_safe_https
      validate :business_belongs_to_customer_account

      private

      def events_must_be_valid
        unless events.is_a?(Array) && events.any? && events.all? { |ev| ev.is_a?(String) && ev.strip.present? }
          errors.add(:events, 'must be a non-empty array of event names')
        end
      end

      def url_must_be_ssrf_safe_https
        return if url.blank?

        uri = URI.parse(url.to_s.strip)
        unless uri.is_a?(URI::HTTPS) && uri.host.present?
          errors.add(:url, 'must be a valid HTTPS URL')
          return
        end

        host = uri.host.downcase.delete_prefix('[').delete_suffix(']')
        if host == 'localhost' || host.end_with?('.localhost', '.local', '.internal')
          errors.add(:url, 'must not target localhost or internal hostnames')
          return
        end

        begin
          ip = IPAddr.new(host)
          if BLOCKED_CIDRS.any? { |cidr| cidr.include?(ip) }
            errors.add(:url, 'must not target loopback, link-local, or private IP ranges')
          end
        rescue IPAddr::InvalidAddressError
          # Domain name, not a raw IP literal — allowed after hostname checks above
        end
      rescue URI::InvalidURIError
        errors.add(:url, 'must be a valid HTTPS URL')
      end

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
