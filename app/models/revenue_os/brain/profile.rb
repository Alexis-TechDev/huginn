module RevenueOS
  module Brain
    class Profile < ActiveRecord::Base
      self.table_name = 'business_brains'

      AUTONOMY_LEVELS = %w[A0 A1 A2 A3 A4 A5].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business', inverse_of: :business_brain
      belongs_to :updated_by_user, class_name: 'User', optional: true
      has_many :entries, class_name: 'RevenueOS::Brain::Entry',
               foreign_key: :business_brain_id, dependent: :destroy, inverse_of: :business_brain

      validates :business_id, uniqueness: true
      validates :ai_autonomy_level, inclusion: { in: AUTONOMY_LEVELS }
      validate :prohibited_claims_must_be_string_array
      validate :business_belongs_to_customer_account

      private

      def prohibited_claims_must_be_string_array
        unless prohibited_claims.is_a?(Array) && prohibited_claims.all? { |item| item.is_a?(String) && item.strip.present? }
          errors.add(:prohibited_claims, 'must be an array of non-empty strings')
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
