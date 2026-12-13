class Admin::CompaniesController < ApplicationController
  before_action :authenticate_admin!
  before_action :load_client, only: [:edit, :update]

  def index
    @companies = LeadIntelligence::Business.order(:name)
    @manageable_ids = current_user.lead_intelligence_memberships.where(role: %w[admin owner]).pluck(:business_id)
  end

  def new
    @company = LeadIntelligence::Business.new
  end

  def create
    @company = LeadIntelligence::Business.new(profile_params)
    @company.key = "client_#{SecureRandom.hex(8)}"
    LeadIntelligence::Business.transaction do
      actor = locked_admin!
      @company.save!
      @company.memberships.create!(user: actor, role: 'owner')
    end
    destination = if params[:configure_geography] == '1'
                    workspace_geography_path(business: @company.key)
                  elsif params[:configure_telegram] == '1'
                    edit_admin_company_telegram_path(@company)
                  else
                    admin_companies_path
                  end
    redirect_to destination, notice: "Created #{@company.name}."
  rescue ActiveRecord::RecordInvalid
    render :new, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotFound
    head :forbidden
  end

  def edit
  end

  def update
    saved = @company.with_lock do
      locked_admin!
      @company.update(profile_params)
    end
    if saved
      redirect_to admin_companies_path, notice: "Updated #{@company.name}."
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotFound
    head :forbidden
  end

  private

  def locked_admin!
    actor = User.lock.find(current_user.id)
    raise ActiveRecord::RecordNotFound unless actor.admin? && actor.active_for_authentication?

    actor
  end

  def load_client
    @company = LeadIntelligence::Business.find(params[:id])
    raise ActiveRecord::RecordNotFound unless @company.client_profile?
  end

  def profile_params
    params.require(:company).permit(:name, :category, :services, :search_keywords)
  end
end
