module RevenueOS
  module Brain
    class Entry < ActiveRecord::Base
      self.table_name = 'business_brain_entries'

      CATEGORIES = %w[
        offer
        pricing_rule
        faq
        policy
        icp
        objection
        competitor
        brand_guideline
        case_study
      ].freeze
      STATUSES = %w[draft approved archived].freeze

      belongs_to :business_brain, class_name: 'RevenueOS::Brain::Profile', inverse_of: :entries
      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'
      belongs_to :approved_by_user, class_name: 'User', optional: true

      scope :approved, -> { where(status: 'approved') }
      scope :draft, -> { where(status: 'draft') }
      scope :archived, -> { where(status: 'archived') }

      validates :category, inclusion: { in: CATEGORIES }
      validates :title, presence: true, length: { maximum: 200 }
      validates :content, presence: true
      validates :status, inclusion: { in: STATUSES }
      validates :version, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
      validate :tenant_consistency

      private

      def tenant_consistency
        return if business_brain_id.nil?

        brain = business_brain || RevenueOS::Brain::Profile.find_by(id: business_brain_id)
        if brain.nil? || brain.customer_account_id != customer_account_id || brain.business_id != business_id
          errors.add(:business_brain, 'must match customer_account and business')
        end
      end
    end
  end
end
