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
      @company.save!
      @company.memberships.create!(user: current_user, role: 'owner')
    end
    redirect_to admin_companies_path, notice: "Created #{@company.name}."
  rescue ActiveRecord::RecordInvalid
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    if @company.update(profile_params)
      redirect_to admin_companies_path, notice: "Updated #{@company.name}."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def load_client
    @company = LeadIntelligence::Business.find(params[:id])
    raise ActiveRecord::RecordNotFound unless @company.client_profile?
  end

  def profile_params
    params.require(:company).permit(:name, :category, :services, :search_keywords)
  end
end
