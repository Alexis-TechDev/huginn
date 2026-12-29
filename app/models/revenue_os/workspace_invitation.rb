module RevenueOS
  class WorkspaceInvitation < ActiveRecord::Base
    self.table_name = 'workspace_invitations'

    ACCOUNT_ROLES = %w[admin member].freeze
    WORKSPACE_ROLES = LeadIntelligence::Membership::ROLES
    STATUSES = %w[pending accepted revoked expired].freeze
    TOKEN_DIGEST_FORMAT = /\A[0-9a-f]{64}\z/.freeze

    belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount', inverse_of: :workspace_invitations
    belongs_to :business, class_name: 'LeadIntelligence::Business', optional: true
    belongs_to :invited_by_user, class_name: 'User'
    belongs_to :accepted_by_user, class_name: 'User', optional: true

    before_validation :normalize_email

    scope :pending_unexpired, ->(now = Time.current) { where(status: 'pending').where('expires_at > ?', now) }

    validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
    validates :account_role, inclusion: { in: ACCOUNT_ROLES }
    validates :workspace_role, inclusion: { in: WORKSPACE_ROLES }, allow_nil: true
    validates :token_digest, presence: true, uniqueness: true, format: { with: TOKEN_DIGEST_FORMAT }
    validates :status, inclusion: { in: STATUSES }
    validates :expires_at, presence: true
    validate :business_belongs_to_customer_account
    validate :workspace_role_requires_business

    def pending_and_unexpired?(now = Time.current)
      status == 'pending' && expires_at.present? && expires_at > now
    end

    private

    def normalize_email
      self.email = email.to_s.downcase.strip if email.present?
    end

    def business_belongs_to_customer_account
      return if business_id.nil?

      target = business || LeadIntelligence::Business.find_by(id: business_id)
      if target.nil? || target.customer_account_id != customer_account_id
        errors.add(:business, 'must belong to the same customer account')
      end
    end

    def workspace_role_requires_business
      return if workspace_role.nil? || business_id.present?

      errors.add(:workspace_role, 'requires a target business workspace')
    end
  end
end
