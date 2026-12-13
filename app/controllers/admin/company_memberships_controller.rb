class Admin::CompanyMembershipsController < ApplicationController
  before_action :authenticate_admin!

  def index
    @companies = active_companies.order(:name)
    @users = User.where(deactivated_at: nil).order(:username)
  end

  def create
    fields = params.require(:membership).permit(:business, :user_id, :role)
    role = fields[:role]
    unless LeadIntelligence::Membership::ROLES.include?(role)
      return redirect_to admin_company_memberships_path, alert: 'Choose a valid company role.'
    end

    message = LeadIntelligence::Membership.transaction do
      company = active_companies.lock.find_by!(key: fields[:business])
      user = User.where(deactivated_at: nil).find(fields[:user_id])
      membership = company.memberships.lock.find_or_initialize_by(user: user)
      if membership.persisted?
        "#{user.username} already has the #{membership.role} role at #{company.name}."
      else
        membership.update!(role: role)
        Rails.logger.info("Company membership granted actor_id=#{current_user.id} user_id=#{user.id} business_id=#{company.id} role=#{role}")
        "Granted #{user.username} the #{role} role at #{company.name}."
      end
    end
    redirect_to admin_company_memberships_path, notice: message
  rescue ActiveRecord::RecordNotFound
    redirect_to admin_company_memberships_path, alert: 'Choose an active company and user.'
  end

  private

  def active_companies
    LeadIntelligence::Business.where(active: true)
  end
end
