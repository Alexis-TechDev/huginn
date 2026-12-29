require 'uri'

module RevenueOS
  module Ecosystem
    class WhiteLabelProfile < ActiveRecord::Base
      self.table_name = 'revenue_os_white_label_profiles'

      HEX_COLOR_FORMAT = /\A#[0-9A-Fa-f]{6}\z/.freeze
      DOMAIN_FORMAT = /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+\z/.freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :updated_by_user, class_name: 'User', optional: true

      before_validation :normalize_fields

      validates :customer_account_id, uniqueness: true
      validates :brand_name, presence: true, length: { maximum: 150 }
      validates :primary_color_hex, presence: true, format: { with: HEX_COLOR_FORMAT }
      validates :accent_color_hex, presence: true, format: { with: HEX_COLOR_FORMAT }
      validates :custom_domain, format: { with: DOMAIN_FORMAT }, uniqueness: { allow_nil: true }, allow_nil: true
      validates :support_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
      validate :logo_url_must_be_https

      private

      def normalize_fields
        self.brand_name = brand_name.to_s.strip if brand_name.present?
        self.custom_domain = custom_domain.present? ? custom_domain.to_s.downcase.strip : nil
        self.logo_url = logo_url.present? ? logo_url.to_s.strip : nil
        self.support_email = support_email.present? ? support_email.to_s.downcase.strip : nil
      end

      def logo_url_must_be_https
        return if logo_url.nil?

        uri = URI.parse(logo_url)
        unless uri.is_a?(URI::HTTPS) && uri.host.present? && !uri.host.include?(' ')
          errors.add(:logo_url, 'must be a valid HTTPS URL with a host')
        end
      rescue URI::InvalidURIError
        errors.add(:logo_url, 'must be a valid HTTPS URL')
      end
    end
  end
end
