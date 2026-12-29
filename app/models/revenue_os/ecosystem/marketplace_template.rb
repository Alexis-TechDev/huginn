module RevenueOS
  module Ecosystem
    class MarketplaceTemplate < ActiveRecord::Base
      self.table_name = 'revenue_os_marketplace_templates'

      CATEGORIES = %w[brain_playbook funnel_blueprint content_pack sales_sequence].freeze
      VISIBILITIES = %w[private account marketplace].freeze
      STATUSES = %w[draft published archived].freeze
      SLUG_FORMAT = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/.freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'

      before_validation :normalize_slug

      validates :slug, presence: true, length: { maximum: 100 },
                       format: { with: SLUG_FORMAT },
                       uniqueness: { scope: :business_id }
      validates :title, presence: true, length: { maximum: 200 }
      validates :category, presence: true, inclusion: { in: CATEGORIES }
      validates :visibility, presence: true, inclusion: { in: VISIBILITIES }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validates :install_count, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
      validate :payload_must_be_hash
      validate :business_belongs_to_customer_account

      private

      def normalize_slug
        self.slug = slug.to_s.downcase.strip if slug.present?
      end

      def payload_must_be_hash
        errors.add(:payload, 'must be a JSON object') unless payload.is_a?(Hash)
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
