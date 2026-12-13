class GeographicPoliciesController < ApplicationController
  wrap_parameters false
  before_action :prevent_caching, prepend: true
  before_action :authorize_company
  rate_limit to: 45, within: 1.minute, name: 'lookup', only: [:places, :nearby], by: -> { current_user.id },
    with: -> { render json: {error: 'Too many lookups. Try again in a minute.'}, status: :too_many_requests }
  rate_limit to: 20, within: 1.minute, name: 'write', only: :update, by: -> { current_user.id },
    with: -> { render json: {error: 'Too many saves. Try again in a minute.'}, status: :too_many_requests }

  content_security_policy only: :edit do |policy|
    policy.default_src :none
    policy.script_src :self
    policy.style_src :self
    policy.img_src :self
    policy.connect_src :self
    policy.frame_ancestors :none
    policy.base_uri :none
    policy.form_action :self
  end

  Policy = LeadIntelligence::GeographicPolicy
  Lookup = LeadIntelligence::GeographicLookup
  rescue_from Lookup::Unavailable do
    render json: {error: 'Location lookup is temporarily unavailable.'}, status: :service_unavailable
  end
  rescue_from Policy::Invalid, ActionController::ParameterMissing do |error|
    render json: {error: error.message}, status: :unprocessable_entity
  end
  rescue_from ActionController::InvalidAuthenticityToken do
    render json: {error: 'Reload this page before saving.'}, status: :unprocessable_entity
  end

  def edit
    response.headers['Permissions-Policy'] = 'geolocation=(self)'
    render layout: false
  end

  def show
    policy = Policy.find_by(business: @company)
    render json: serialized(policy)
  end

  def update
    fields = params.require(:geographic_policy)
    raise Policy::Invalid, 'Reload the policy before saving.' unless fields.is_a?(ActionController::Parameters) &&
      fields[:revision].is_a?(Integer) && fields[:revision] >= 0

    settings = Policy.normalize(fields.to_unsafe_h)
    result = @company.with_lock do
      next :denied unless authorized?(@company, lock: true)

      policy = Policy.find_or_initialize_by(business: @company)
      next :stale unless policy.revision.to_i == fields[:revision]

      existing = Policy.with_remote_defaults(policy.settings || {})
      if policy.new_record? || existing != settings
        policy.update!(settings: settings, revision: policy.revision.to_i + 1)
        policy.events.create!(actor_id: current_user.id, revision: policy.revision, settings: settings)
      end
      policy
    end
    case result
    when :denied then head :forbidden
    when :stale then render json: {error: 'This policy changed in another editor. Reload it before saving.'}, status: :conflict
    else render json: serialized(result)
    end
  end

  def places
    render json: {places: Lookup.new.search(params[:geo_query])}
  end

  def nearby
    places = Lookup.new.nearby(params[:place_id])
    return head :not_found unless places

    render json: {places: places}
  end

  private

  def serialized(policy)
    lookup = Lookup.new
    references = begin
      lookup.reference_points
    rescue Lookup::Unavailable
      []
    end
    catalogue = Lookup::Catalogue.new
    settings = policy&.settings || Policy.default_for(@company.key, lookup: Lookup.new(provider: catalogue))
    {company: @company.key, revision: policy&.revision || 0, settings: Policy.with_remote_defaults(settings),
     reference_points: references, remote_country_options: catalogue.countries.map { |country| country.slice('id', 'label') }}
  end

  def prevent_caching
    response.headers['Cache-Control'] = 'no-store'
  end

  def authorize_company
    @company = LeadIntelligence::Business.find_by(key: params[:business], active: true)
    head :forbidden unless @company && authorized?(@company)
  end

  def authorized?(company, lock: false)
    return false unless company.active?

    memberships = company.memberships.where(user_id: current_user.id)
    membership = (lock ? memberships.lock : memberships).first
    accounts = lock ? User.lock : User
    actor = accounts.find_by(id: current_user.id)
    actor&.active_for_authentication? && (actor.admin? || membership&.can_manage_sources?)
  end
end
