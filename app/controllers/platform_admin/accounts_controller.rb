# frozen_string_literal: true

module PlatformAdmin
  class AccountsController < BaseController
    ALLOWED_STATUS_UPDATES = %w[active suspended closed].freeze

    before_action -> { require_platform_role!('super_admin', 'support_admin', 'finance_admin', 'security_admin') }, only: [:index]
    before_action -> { require_platform_role!('super_admin', 'support_admin', 'finance_admin') }, only: [:update]

    def index
      accounts = ::RevenueOS::CustomerAccount.includes(:owner, :businesses).order(created_at: :desc, id: :desc).limit(100)
      render json: {
        accounts: accounts.map { |a| serialize_account(a) }
      }, status: 200
    end

    def update
      account = ::RevenueOS::CustomerAccount.find(params[:id])
      next_status = params.require(:status).to_s.strip
      unless ALLOWED_STATUS_UPDATES.include?(next_status)
        raise ArgumentError, "Invalid account status: #{next_status}"
      end

      prev_status = account.status
      ActiveRecord::Base.transaction do
        account.update!(status: next_status)
        ::RevenueOS::PlatformAdmin::AuditEntry.record!(
          event_type: 'platform_admin.account.status_updated',
          actor: current_user,
          customer_account: account,
          target: account,
          metadata: {
            account_slug: account.slug,
            previous_status: prev_status,
            status: next_status
          }
        )
      end

      render json: { account: serialize_account(account) }, status: 200
    end

    private

    def serialize_account(account)
      {
        id: account.id,
        slug: account.slug,
        name: account.name,
        status: account.status,
        owner_user_id: account.owner_user_id,
        owner_email: account.owner&.email,
        workspace_count: account.businesses.size,
        created_at: account.created_at&.iso8601
      }
    end
  end
end
