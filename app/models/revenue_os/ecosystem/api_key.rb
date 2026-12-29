module RevenueOS
  module Ecosystem
    class ApiKey < ActiveRecord::Base
      self.table_name = 'revenue_os_api_keys'

      ALLOWED_SCOPES = %w[
        opportunities:read
        opportunities:write
        deals:read
        metrics:read
        content:read
      ].freeze
      STATUSES = %w[active revoked].freeze
      TOKEN_DIGEST_FORMAT = /\A[0-9a-f]{64}\z/.freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'

      validates :name, presence: true, length: { maximum: 150 }
      validates :key_prefix, presence: true, length: { maximum: 32 }
      validates :token_digest, presence: true, uniqueness: true, format: { with: TOKEN_DIGEST_FORMAT }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validate :scopes_must_be_valid
      validate :business_belongs_to_customer_account

      private

      def scopes_must_be_valid
        unless scopes.is_a?(Array) && scopes.any? && scopes.all? { |s| s.is_a?(String) && ALLOWED_SCOPES.include?(s) }
          errors.add(:scopes, "must be a non-empty array of allowed scopes (#{ALLOWED_SCOPES.join(', ')})")
        end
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
