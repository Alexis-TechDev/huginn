module RevenueOS
  class CustomerAccount < ActiveRecord::Base
    self.table_name = 'customer_accounts'

    STATUSES = %w[active trial suspended closed].freeze
    OPERATIONAL_STATUSES = %w[active trial].freeze
    SLUG_FORMAT = /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/.freeze

    belongs_to :owner, class_name: 'User', foreign_key: :owner_user_id
    has_many :account_memberships, class_name: 'RevenueOS::AccountMembership',
             foreign_key: :customer_account_id, dependent: :destroy, inverse_of: :customer_account
    has_many :users, through: :account_memberships
    has_many :businesses, class_name: 'LeadIntelligence::Business',
             foreign_key: :customer_account_id, dependent: :nullify, inverse_of: :customer_account
    has_many :workspace_invitations, class_name: 'RevenueOS::WorkspaceInvitation',
             foreign_key: :customer_account_id, dependent: :destroy, inverse_of: :customer_account
    has_many :account_subscriptions, class_name: 'RevenueOS::AccountSubscription',
             foreign_key: :customer_account_id, dependent: :destroy, inverse_of: :customer_account
    has_many :budget_allocations, class_name: 'RevenueOS::Finance::BudgetAllocation',
             foreign_key: :customer_account_id, dependent: :destroy, inverse_of: :customer_account

    scope :operational, -> { where(status: OPERATIONAL_STATUSES) }

    validates :name, presence: true, length: { maximum: 150 }
    validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }
    validates :status, inclusion: { in: STATUSES }

    def operational?
      OPERATIONAL_STATUSES.include?(status)
    end

    def current_subscription
      account_subscriptions.order(starts_at: :desc, id: :desc).first
    end
  end
end
