class WorkspaceLeadsController < ApplicationController
  PRIORITIES = %w[hot warm cold irrelevant].freeze
  STAGES = LeadIntelligence::Lead::PIPELINE
  DESTINATIONS = STAGES.values.map { |_label, statuses| statuses.first }.freeze
  SORTS = {
    'recent' => { created_at: :desc, id: :desc }, 'oldest' => { created_at: :asc, id: :asc },
    'score' => { score: :desc, id: :desc }, 'updated' => { updated_at: :desc, id: :desc },
    'geography' => [Arel.sql(<<~SQL.squish), {score: :desc, id: :desc}]
      COALESCE((SELECT CASE
        WHEN geographic.evidence @> '[{"provenance":"reviewer"}]'::jsonb
          OR geographic.evidence @> '[{"superseded":true}]'::jsonb THEN 3
        ELSE CASE geographic.decision->>'status'
          WHEN 'primary' THEN 0 WHEN 'secondary' THEN 1 WHEN 'remote' THEN 2
          WHEN 'excluded' THEN 4 WHEN 'outside' THEN 4 ELSE 3 END
        END
        FROM lead_intelligence_geographic_decisions geographic
        WHERE geographic.lead_id = lead_intelligence_leads.id AND geographic.business = lead_intelligence_leads.business
        ORDER BY geographic.id DESC LIMIT 1), 3)
    SQL
  }.freeze
  PER_PAGE = 20
  BOARD_PREVIEW = 8
  SUMMARY_COLUMNS = %i[id title source score priority status updated_at source_published_at created_at].freeze

  wrap_parameters false
  before_action :no_store, prepend: true
  rate_limit to: 180, within: 1.minute, name: "read", only: [:index, :show], by: -> { current_user.id },
    with: -> { render_error('rate_limited', :too_many_requests) }
  rate_limit to: 40, within: 1.minute, name: "write", only: :update, by: -> { current_user.id },
    with: -> { render_error('rate_limited', :too_many_requests) }
  rescue_from ActiveRecord::RecordNotFound, with: -> { render_error('not_found', :not_found) }
  rescue_from ActiveRecord::RecordInvalid, with: -> { render_error('invalid_update', :unprocessable_entity) }
  rescue_from ActionController::InvalidAuthenticityToken, with: -> { render_error('invalid_csrf', :unprocessable_entity) }

  def index
    return render_error('workspace_forbidden', :forbidden) unless workspace_access
    scope = visible_leads
    query, priority, stage, sort, view, page = params.values_at(:q, :priority, :stage, :sort, :view, :page)
    unless valid_filters?(query, priority, stage, sort, view, page)
      return render_error('invalid_filters', :unprocessable_entity)
    end
    if query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.strip)}%"
      scope = scope.where('title ILIKE :term OR source ILIKE :term OR content ILIKE :term', term: pattern)
    end
    scope = scope.where(priority: priority) if priority.present?
    scope = scope.where(status: STAGES.fetch(stage).last) if stage.present?
    ordered = scope.order(SORTS.fetch(sort.presence || 'recent'))
    if view == 'board'
      counts = scope.group(:status).count
      columns = STAGES.map do |key, (label, statuses)|
        { key: key, label: label, total: counts.values_at(*statuses).compact.sum,
          leads: ordered.select(*SUMMARY_COLUMNS).where(status: statuses).limit(BOARD_PREVIEW).map { |lead| summary(lead) } }
      end
      render json: { business: business, columns: columns, total: columns.sum { |column| column[:total] }, stages: stage_options, priorities: PRIORITIES }
    else
      page_number = (page.presence || '1').to_i
      rows = ordered.select(*SUMMARY_COLUMNS).offset((page_number - 1) * PER_PAGE).limit(PER_PAGE)
      render json: { business: business, leads: rows.map { |lead| summary(lead) },
        total: scope.count, page: page_number, per_page: PER_PAGE, stages: stage_options, priorities: PRIORITIES }
    end
  end

  def show
    return render_error('workspace_forbidden', :forbidden) unless workspace_access
    render json: detail(visible_leads.includes(:user).find(params[:id]))
  end

  def update
    # Require the route to supply tenant and record identity. Reject shadow identifiers and extra fields.
    return render_error('payload_too_large', 413) if request.content_length.to_i > 28_000
    body = request.request_parameters
    return render_error('invalid_update', :unprocessable_entity) unless request.media_type == 'application/json' &&
      body.keys.sort == %w[edit_value operation version] && body['version'].is_a?(String) && body['version'].present? && body['version'].bytesize <= 64
    LeadIntelligence::Lead.transaction do
      return render_error('workspace_forbidden', :forbidden) unless workspace_access(lock: true)
      lead = visible_leads.lock.find(request.path_parameters.fetch(:id))
      return render_error('conflict', :conflict) unless body['version'] == lead.crm_version
      changes = change_for(lead, body['operation'], body['edit_value'])
      return render_error('invalid_update', :unprocessable_entity) unless changes
      attributes, activity = changes
      audit = { 'text' => activity, 'by' => current_user.username, 'actor_id' => current_user.id,
        'at' => Time.current.iso8601(6), 'kind' => body['operation'] }
      lead.update!(attributes.merge(review_notes: lead.review_notes + [audit], updated_at: lead.next_crm_timestamp))
      render json: detail(lead)
    end
  end

  private

  def no_store
    response.headers['Cache-Control'] = 'no-store'
  end

  def render_error(code, status)
    render json: { error: code }, status: status
  end

  def business
    request.path_parameters.fetch(:business)
  end

  def workspace_access(lock: false)
    @membership = LeadIntelligence::WorkspaceLeads.membership(current_user, business, lock: lock)
  end

  def visible_leads
    LeadIntelligence::WorkspaceLeads.visible_to(current_user, keys: [business],
      assigned_keys: @membership.can_manage_sources? ? [business] : [])
  end

  def valid_filters?(query, priority, stage, sort, view, page)
    [query, priority, stage, sort, view, page].all? { |value| value.nil? || value.is_a?(String) } &&
      (query.nil? || query.bytesize <= 240) &&
      (priority.blank? || PRIORITIES.include?(priority)) &&
      (stage.blank? || STAGES.key?(stage)) &&
      (sort.blank? || SORTS.key?(sort)) &&
      (view.blank? || view == 'board') &&
      (page.blank? || (page.match?(/\A[1-9]\d{0,5}\z/) && page.to_i <= 10_000))
  end

  def stage_options
    STAGES.map { |key, (label, statuses)| { key: key, label: label, status: statuses.first } }
  end

  def summary(lead)
    { id: lead.id.to_s, title: lead.title, source: lead.source, score: lead.score,
      priority: lead.priority, status: lead.status, version: lead.crm_version,
      received_at: (lead.source_published_at || lead.created_at).iso8601 }
  end

  def detail(lead)
    facts = lead.analysis_details.slice('intent_direction', 'urgency', 'location', 'stated_budget', 'confidence')
      .select { |_key, value| value.is_a?(String) || value.is_a?(Numeric) }
    activity = lead.review_notes.last(100).reverse.map do |entry|
      { kind: %w[stage followup note approval].include?(entry['kind']) ? entry['kind'] : 'note',
        text: entry['text'], by: entry['by'], at: entry['at'] }
    end
    { business: business, lead: summary(lead).merge(
      source_url: public_url(lead.source_url), evidence: lead.content, intent: lead.intent,
      geography: LeadIntelligence::GeographicDecision.summary(lead),
      qualification: facts, recorded_location: lead.location.presence, owner: lead.user.username, reviewer: lead.assigned_reviewer.username,
      followup_at: lead.next_follow_up_at&.iso8601, activity: activity, stages: stage_options,
      legacy_path: lead_intelligence_path(lead, business: business)
    ) }
  end

  def public_url(url)
    parsed = URI.parse(url)
    url if %w[http https].include?(parsed.scheme) && parsed.host.present? && parsed.userinfo.nil?
  rescue URI::InvalidURIError
    nil
  end

  def change_for(lead, operation, value)
    case operation
    when 'stage'
      return unless DESTINATIONS.include?(value) && value != lead.status
      [{ status: value }, "Stage changed from #{lead.status.humanize} to #{value.humanize}."]
    when 'note'
      return unless value.is_a?(String) && value.bytesize <= LeadIntelligence::Lead::MAX_NOTE_BYTES && value.strip.present?
      [{}, value.strip]
    when 'followup'
      return [{ next_follow_up_at: nil }, 'Follow-up cleared.'] if value.nil? && lead.next_follow_up_at
      time = LeadIntelligence::CrmFollowup.parse(value)
      return if time == lead.next_follow_up_at
      [{ next_follow_up_at: time }, "Follow-up scheduled for #{time.utc.iso8601}."]
    end
  rescue ArgumentError
    nil
  end
end
