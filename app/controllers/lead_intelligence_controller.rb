class LeadIntelligenceController < ApplicationController
  layout 'command_centre'
  prepend_before_action :no_store
  before_action :workspace
  before_action :load_lead, only: [:show, :notify_lead]
  def index
    @section = params[:section].presence || 'Overview'
    raise ActiveRecord::RecordNotFound unless DfsInterfaceHelper::SECTIONS.keys.include?(@section)
    @days = %w[7 30 90].include?(params[:days]) ? params[:days].to_i : (@section == 'Analytics' ? 30 : 7)
    start = Date.current - (@days - 1)
    metrics = @section == 'Analytics' ? @scope.where(created_at: start.in_time_zone..Time.current) : @scope
    @counts = metrics.group(:priority).count
    @stages = metrics.group(:status).count
    @origins = metrics.group(:source).order(Arel.sql('COUNT(*) DESC')).limit(10).count
    @performance = metrics.group(:business, :status).count
    @total = @counts.values.sum
    @followups = metrics.where.not(next_follow_up_at: nil).count
    @leads = @scope.order(created_at: :desc)
    if params[:q].present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.first(160).downcase)}%"
      @leads = @leads.where('LOWER(title) LIKE :q OR LOWER(content) LIKE :q OR LOWER(source) LIKE :q', q: pattern)
    end
    @leads = @leads.where(priority: params[:priority]) if params[:priority].present?
    @board = @section == 'Pipeline' && (params[:view] == 'board' || (params[:view].blank? && params[:lead_id].present?))
    if @board
      stages = LeadIntelligence::Lead::PIPELINE
      @leads = @leads.where(status: stages.values.flat_map(&:last))
      @leads = @leads.where(status: stages.fetch(params[:stage]).last) if stages.key?(params[:stage])
      @selected_lead = @scope.find(params[:lead_id]) if params[:lead_id].present?
    elsif params[:stage].present?
      @leads = @leads.where(status: params[:stage])
    end
    if @section == 'Pipeline'
      if params[:min_score].to_s.match?(/\A\d{1,3}\z/) && params[:min_score].to_i <= 100
        @leads = @leads.where(score: params[:min_score].to_i..100)
      end
      from = pipeline_date(params[:from])
      through = pipeline_date(params[:through])
      @leads = @leads.where(created_at: from.in_time_zone..) if from
      @leads = @leads.where('created_at < ?', through.next_day.in_time_zone) if through
    end
    if params[:source].present?
      @leads = @leads.where(source: params[:source].to_s.first(100))
    end
    @leads = @leads.where(score: 80..100) if params[:scored] == 'high'
    @leads = @leads.where(next_follow_up_at: ..Time.current) if params[:due] == '1' && @section == 'Followups'
    approvals = @scope.where("COALESCE(response_draft, '') <> '' AND (approved_draft IS NULL OR approved_draft <> response_draft)")
    scheduled = @scope.active.where.not(status: 'converted').where.not(next_follow_up_at: nil)
    @due_count = scheduled.where(next_follow_up_at: ..Time.current).count
    @pending_count = approvals.count
    @leads = @leads.merge(approvals) if @section == 'Approvals'
    @leads = @leads.merge(scheduled).reorder(:next_follow_up_at) if @section == 'Followups'
    if %w[Overview Analytics].include?(@section)
      @activity = @scope.where(created_at: start.in_time_zone..Time.current).pluck(:created_at).map { |time| time.in_time_zone.to_date }.tally
      @activity_days = (start..Date.current).to_a
    end
    @board_counts = @leads.unscope(:order).group(:status).count if @board
    @leads = @leads.includes(:business_record).page(params[:page]).per(25)
    @receivers = current_user.agents.where(type: 'Agents::LeadDiscoveryAgent').select { |a| @keys.include?(a.options['business']) || (@business.nil? && a.options['business'].blank? && (@keys & LeadIntelligence::Lead::BUSINESSES).size == 2) }
    @customer_sources = current_user.agents.where(type:'Agents::CustomerSourceAgent').select { |agent| @keys.include?(agent.options['business']) }
    collector_ids = @customer_sources.map(&:id) + @receivers.flat_map { |receiver| receiver.sources.pluck(:id) }
    @workflows = current_user.agents.where(id: collector_ids | @receivers.map(&:id))
    policy = LeadIntelligence::AiManagement::Policy.find_by(business: @business) if @manageable.include?(@business)
    @managed_ai_profiles = LeadIntelligence::AiManagement::Profile.where(policy_id: policy.id, enabled: true).order(:rank, :id) if policy
    @collector_count = current_user.agents.where(id: collector_ids, disabled: false).count
    @workflow_logs = AgentLog.where(agent_id: @workflows.select(:id)).includes(:agent).order(created_at: :desc).limit(15) if @section == 'Workflows'
    if @section == 'Intelligence'
      @analysis_history = @scope.where("analysis_details::jsonb ? 'method'").order(updated_at: :desc).limit(15)
    end
  end
  def show; end

  def outreach
    data = params[:conversation]
    return head :unprocessable_entity unless data.is_a?(ActionController::Parameters)

    fields = data.permit(:operation, :channel, :body, :reference, :version)
    operation = fields[:operation]
    version = fields.delete(:version)
    result = LeadIntelligence::Lead.transaction do
      lock_crm_lead!(manage: true)
      raise ActiveRecord::RecordNotFound if operation == 'assign' && @lead.user_id != current_user.id

      # Recording a received message can apply an opt-out. Restrictive safety
      # actions must remain available even if another editor updated the lead.
      unless %w[inbound revoke stop takeover draft_only].include?(operation)
        next :missing_version unless canonical_crm_version?(version)
        next :conflict unless version == @lead.crm_version
      end

      if operation == 'send_email'
        LeadIntelligence::ApprovedEmail.deliver!(@lead, fields[:reference], actor: current_user)
      else
        LeadIntelligence::Outreach.record!(@lead, **fields.to_h.symbolize_keys)
      end
      :saved
    end
    case result
    when :missing_version
      return crm_edit_error('Reload the lead before saving.', :unprocessable_entity)
    when :conflict
      @submitted_draft = fields[:body] if operation == 'edit'
      return crm_edit_error('This lead changed. Review the current conversation before saving again.', :conflict)
    end

    notice = operation == 'send_email' ? 'Approved intent recorded. External delivery is disabled.' : 'Conversation saved'
    redirect_to lead_intelligence_path(@lead, business: @business, anchor: 'conversation'), status: :see_other, notice: notice
  rescue ArgumentError, ActiveRecord::RecordInvalid => error
    redirect_to lead_intelligence_path(@lead, business: @lead.business, anchor: 'conversation'), alert: error.message
  end
  def create
    authorize_business!(params.require(:source)[:business], manage: true)
    source = current_user.lead_intelligence_sources.create!(params.require(:source).permit(:name, :feed_url, :business, :enabled))
    redirect_to lead_intelligence_index_path(business: @business), notice: "Source #{source.name} added"
  rescue ActiveRecord::RecordInvalid => e
    redirect_to lead_intelligence_index_path, alert: e.message
  end
  def ingest
    expected = ENV['LEAD_INGEST_TOKEN'].to_s
    if expected.blank? || !ActiveSupport::SecurityUtils.secure_compare(request.headers['X-Lead-Ingest-Token'].to_s, expected)
      return render json: {error: 'Unauthorized'}, status: :unauthorized
    end
    authorize_business!(params.require(:lead)[:business])
    lead = LeadIntelligence::Processor.ingest!(user: current_user, **params.require(:lead).permit(:business, :source, :source_url, :content, :title, :author, :location).to_h.symbolize_keys)
    render json: {id: lead.id, priority: lead.priority, score: lead.score, url: lead_intelligence_path(lead)}, status: :ok
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    render json: {error: e.message}, status: :unprocessable_entity
  end
  def update
    data = params[:lead]
    return head :unprocessable_entity unless data.is_a?(ActionController::Parameters)

    LeadIntelligence::Lead.transaction do
      membership = lock_crm_lead!
      version = data[:version]
      return crm_edit_error('Reload the lead before saving.', :unprocessable_entity) unless valid_crm_version?(version)
      unless version == @lead.crm_version
        @submitted_note = data[:note] if valid_crm_note?(data[:note])
        return crm_edit_error('This lead changed. Review the current details before saving again.', :conflict)
      end

      attrs = {}
      entries = []
      envelope = nil
      if data.key?(:note)
        return crm_edit_error('Enter a note of up to 4,000 UTF-8 bytes.', :unprocessable_entity) unless valid_crm_note?(data[:note])

        entries << crm_activity('note', normalized_crm_note(data[:note]).strip)
      elsif data[:approve] == '1'
        unless @lead.response_draft.present? && Digest::SHA256.hexdigest(@lead.response_draft) == data[:draft_digest]
          return redirect_to lead_intelligence_path(@lead), alert: 'Draft changed. Review it again.'
        end
        attrs[:approved_draft] = @lead.response_draft
        attrs[:approved_at] = Time.current
        entries << crm_activity('approval', 'Draft approved for manual outreach.')
        envelope = LeadIntelligence::ApprovedEmail.snapshot(@lead)
        raise ActiveRecord::RecordNotFound if envelope && !membership.can_manage_sources?
      else
        if data.key?(:status) && data[:status] != @lead.status
          raise ArgumentError, 'Choose a valid stage.' unless LeadIntelligence::Lead::STATUSES.include?(data[:status])

          attrs[:status] = data[:status]
          entries << crm_activity('stage', "Stage changed from #{@lead.status.humanize} to #{data[:status].humanize}.")
        end
        if data.key?(:next_follow_up_at)
          value = data[:next_follow_up_at]
          # The form displays minute precision. Preserve existing seconds on an unchanged input.
          current = @lead.next_follow_up_at&.in_time_zone&.strftime('%Y-%m-%dT%H:%M')
          if value != current
            time = if value == '' || value.nil?
                     nil
                   else
                     begin
                       LeadIntelligence::CrmFollowup.parse(value, zone: Time.zone)
                     rescue ArgumentError
                       raise ArgumentError, 'Choose a valid, unambiguous follow-up time.'
                     end
                   end
            if time != @lead.next_follow_up_at
              attrs[:next_follow_up_at] = time
              entries << crm_activity('followup', time ? "Follow-up scheduled for #{time.iso8601}." : 'Follow-up cleared.')
            end
          end
        end
      end
      if entries.any?
        @lead.update!(attrs.merge(review_notes: @lead.review_notes + entries, updated_at: @lead.next_crm_timestamp))
      end
      if envelope
        LeadIntelligence::ApprovedEmail.prepare!(@lead,actor:current_user,reviewed_digest:data[:envelope_digest])
      end
    end
    return render json: {id: @lead.id, status: @lead.status} if request.format.json?
    target = if params[:pipeline] == '1'
               lead_intelligence_index_path(section:'Pipeline', business:@business, lead_id:@lead.id)
             else
               lead_intelligence_path(@lead, business:@business)
             end
    redirect_to target, notice: 'Lead updated'
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    return render json: {error: e.message}, status: :unprocessable_entity if request.format.json?
    redirect_to lead_intelligence_path(@lead), alert: e.message
  end
  def analyze
    version = params[:version]
    snapshot = nil
    corrections = previous_evidence = nil
    result = LeadIntelligence::Lead.transaction do
      lock_crm_lead!(owner_only: true, check_account: true)
      next :invalid unless canonical_crm_version?(version)
      next :stale unless version == @lead.crm_version
      snapshot = LeadIntelligence::GeographicAssessment.capture(@lead.business_record)
      corrections = LeadIntelligence::GeographicDecision.corrections(@lead)
      previous_evidence = LeadIntelligence::GeographicDecision.original_evidence(@lead)
    end
    return crm_edit_error('Reload the lead before running analysis.', :unprocessable_entity) if result == :invalid
    return analysis_conflict if result == :stale

    conversation, classification = LeadIntelligence::Processor.analysis_input(@lead)
    assessment = LeadIntelligence::GeographicAssessment.new.call(conversation, classification, snapshot,
      corrections: corrections, previous_evidence: previous_evidence)
    attributes = begin
      LeadIntelligence::Processor.analysis_attributes(@lead, conversation, classification) if assessment.accepted?
    rescue LeadIntelligence::ProviderAnalysis::Unavailable
      nil
    end

    result = LeadIntelligence::Lead.transaction do
      lock_crm_lead!(owner_only: true, check_account: true)
      next :stale unless version == @lead.crm_version &&
        LeadIntelligence::GeographicAssessment.current?(@lead.business_record, snapshot)
      unless assessment.accepted?
        save_geographic_review!(assessment, origin: 'analysis', activity: 'Geographic assessment needs review.')
        next :geography
      end
      next :unavailable unless attributes

      if @lead.outreach_state.values_at('human_controlled', 'stopped').any?
        attributes.delete(:response_draft)
      end
      if attributes.key?(:response_draft) && attributes[:response_draft] != @lead.response_draft
        attributes.merge!(approved_draft: nil, approved_at: nil)
      end
      @lead.update!(attributes.merge(
        review_notes: @lead.review_notes + [crm_activity('analysis', 'Lead analysis updated.')],
        updated_at: @lead.next_crm_timestamp
      ))
      LeadIntelligence::GeographicDecision.record!(@lead, assessment, origin: 'analysis', actor: current_user)
      :saved
    end
    return analysis_conflict if result == :stale
    return crm_edit_error('Analysis is temporarily unavailable.', :service_unavailable) if result == :unavailable
    if result == :geography
      return redirect_to lead_intelligence_path(@lead, business: @business), status: :see_other,
        alert: 'Geographic assessment updated for review. The response draft was preserved.'
    end

    redirect_to lead_intelligence_path(@lead, business: @business), status: :see_other, notice: 'Analysis updated'
  rescue LeadIntelligence::Conversation::Invalid
    crm_edit_error('The original source could not be analyzed safely.', :unprocessable_entity)
  end

  def correct_geography
    fields = params[:geographic_review]
    reason = fields[:reason] if fields.is_a?(ActionController::Parameters)
    valid = fields.is_a?(ActionController::Parameters) && canonical_crm_version?(fields[:version]) &&
      LeadIntelligence::GeographicAssessment::DIMENSIONS.include?(fields[:dimension]) &&
      reason.is_a?(String) && reason.bytesize <= 500 && reason.squish.length >= 10 &&
      !reason.match?(LeadIntelligence::Conversation::COORDINATE_PAIR)
    corrections = previous_evidence = nil
    snapshot = LeadIntelligence::Lead.transaction do
      lock_crm_lead!(manage: true, check_account: true)
      next :invalid unless valid
      next unless @lead.crm_version == fields[:version]

      corrections = LeadIntelligence::GeographicDecision.corrections(@lead)
      previous_evidence = LeadIntelligence::GeographicDecision.original_evidence(@lead)
      LeadIntelligence::GeographicAssessment.capture(@lead.business_record)
    end
    if snapshot == :invalid
      return crm_edit_error('Choose a location and dimension and explain the correction without coordinates.', :unprocessable_entity)
    end
    return analysis_conflict unless snapshot

    place = LeadIntelligence::GeographicLookup.new.find(fields[:place_id])
    return crm_edit_error('Choose a location from the offline catalogue.', :unprocessable_entity) unless place

    evaluator = LeadIntelligence::GeographicAssessment.new
    superseded = corrections.find { |item| item['dimension'] == fields[:dimension] }
    correction = evaluator.reviewer_correction(dimension: fields[:dimension], place: place, source_url: @lead.source_url,
      revision: snapshot.revision, lead_version: fields[:version], reason: reason.squish,
      supersedes: superseded&.fetch('decision_id'))
    conversation, classification = LeadIntelligence::Processor.analysis_input(@lead)
    assessment = evaluator.call(conversation, classification, snapshot, correction: correction,
      corrections: corrections, previous_evidence: previous_evidence)
    unless assessment.decision['reviewer_correction']
      return crm_edit_error('Choose a dimension recorded in the original source.', :unprocessable_entity)
    end
    saved = LeadIntelligence::Lead.transaction do
      lock_crm_lead!(manage: true, check_account: true)
      next false unless @lead.crm_version == fields[:version] &&
        LeadIntelligence::GeographicAssessment.current?(@lead.business_record, snapshot)

      save_geographic_review!(assessment, origin: 'reviewer', activity: 'Reviewer corrected the geographic interpretation.')
      true
    end
    return analysis_conflict unless saved

    redirect_to lead_intelligence_path(@lead, business: @business), status: :see_other, notice: 'Geographic review saved'
  rescue LeadIntelligence::Conversation::Invalid
    crm_edit_error('The geographic review could not be saved.', :unprocessable_entity)
  rescue LeadIntelligence::GeographicLookup::Unavailable
    crm_edit_error('The geographic catalogue is temporarily unavailable.', :service_unavailable)
  end
  def notify_lead
    LeadIntelligence::Processor.notify!(@lead)
    redirect_to lead_intelligence_path(@lead), notice: 'Notification processed'
  rescue => e
    redirect_to lead_intelligence_path(@lead), alert: "Notification failed: #{e.message}"
  end
  def scan
    collectors = current_user.agents.where(type: Agents::CustomerSourceAgent.sti_name, disabled: false)
    feeds = @sources.where(business: @manageable)
    if params[:customer_source_id].present?
      collectors = collectors.where(id: params[:customer_source_id])
      feeds = feeds.none
    end
    queued = 0
    eligible = 0
    collectors.find_each do |agent|
      next unless @manageable.include?(agent.options['business'])
      eligible += 1
      job = Agent.async_check(agent.id, deduplicate: true)
      if params[:customer_source_id].present?
        notice = job ? "Queued #{agent.name} (job #{job.job_id}). Refresh Discovery after the worker finishes." : "No new job queued for #{agent.name}."
        return redirect_to lead_intelligence_index_path(business: @business, section: params[:section]), notice: notice
      end
      queued += 1 if job
    end
    results = LeadIntelligence::FeedScanner.scan!(current_user, sources: feeds)
    failures = results.select(&:error).map { |result| "#{result.source.name}: #{result.error}" }
    redirect_to lead_intelligence_index_path(business: @business, section: params[:section]),
                notice: "#{LeadIntelligence::FeedScanner.summary(results)}. Customer sources: #{queued} queued of #{eligible} eligible. Refresh Discovery for results.",
                alert: failures.join('; ').presence
  rescue => e
    redirect_to lead_intelligence_index_path, alert: "Scan failed: #{e.message}"
  end
  def export
    require 'csv'
    csv = CSV.generate(headers: true) do |rows|
      rows << %w[id business source source_url title author location score priority status created_at]
      @scope.find_each do |lead|
        location = lead.location.presence || lead.analysis_details['location'].presence
        rows << [lead.id, lead.business, lead.source, lead.source_url, lead.title, lead.author, location, lead.score, lead.priority, lead.status, lead.created_at]
      end
    end
    send_data csv, filename: 'lead-intelligence.csv', type: 'text/csv'
  end
  def integration
    authorize_business!(@business, manage: true)
    case params.fetch(:operation)
    when 'probe'
      result = LeadIntelligence::AiManagement.new(actor: current_user, business: @business).probe!(profile_id: params.require(:profile_id))
      raise 'Probe failed' unless result[:status] == 'succeeded'
    when 'channels'
      membership = current_user.lead_intelligence_memberships.find_by!(business: @businesses.find_by!(key: @business))
      membership.update!(muted_channels: %w[email telegram] - Array(params[:enabled]))
    when 'telegram'
      raise 'Telegram tests require company administration'
    when 'email'
      raise 'Missing configuration' unless LeadIntelligence::Alerts.configured?(@business, 'email')
      LeadIntelligenceMailer.connection_test(@business).deliver_now
    else
      return head :bad_request
    end
    redirect_to lead_intelligence_index_path(business: @business, section: %w[providers probe].include?(params[:operation]) ? 'Intelligence' : 'Notifications'), notice: 'Operation completed'
  rescue ActiveRecord::RecordNotFound
    raise
  rescue StandardError => error
    redirect_to lead_intelligence_index_path(business: @business, section: %w[providers probe].include?(params[:operation]) ? 'Intelligence' : 'Notifications'), alert: "Operation failed (#{error.class}). Check configuration and agent logs."
  end

  private

  def lock_crm_lead!(manage: false, owner_only: false, check_account: false)
    @business ||= @scope.where(id: params[:id]).pick(:business)
    raise ActiveRecord::RecordNotFound unless @business

    membership = LeadIntelligence::WorkspaceLeads.membership(current_user, @business, lock: true)
    raise ActiveRecord::RecordNotFound unless membership && (!manage || membership.can_manage_sources?)
    raise ActiveRecord::RecordNotFound if check_account && !User.lock.find_by(id: current_user.id)&.active_for_authentication?

    @manageable.delete(@business)
    @manageable << @business if membership.can_manage_sources?
    @lead = LeadIntelligence::WorkspaceLeads.visible_to(current_user, keys: [@business],
      assigned_keys: owner_only ? [] : @manageable & [@business]).lock.find(params[:id])
    @lead.communication_actor = current_user
    membership
  end

  def save_geographic_review!(assessment, origin:, activity:)
    LeadIntelligence::GeographicDecision.record!(@lead, assessment, origin: origin, actor: current_user)
    @lead.update!(review_notes: @lead.review_notes + [crm_activity('geography', activity)],
      updated_at: @lead.next_crm_timestamp)
  end

  def valid_crm_version?(version)
    version.is_a?(String) && version.present? && version.bytesize <= 64
  end

  def canonical_crm_version?(version)
    version.is_a?(String) && version.match?(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z\z/)
  end

  def analysis_conflict
    crm_edit_error('This lead changed. Review the current details before running analysis again.', :conflict)
  end

  def valid_crm_note?(text)
    text.is_a?(String) && normalized_crm_note(text).bytesize <= LeadIntelligence::Lead::MAX_NOTE_BYTES && text.strip.present?
  end

  def normalized_crm_note(text)
    text.gsub("\r\n", "\n")
  end

  def crm_activity(kind, text)
    { 'kind' => kind, 'text' => text, 'at' => Time.current.iso8601(6),
      'by' => current_user.username, 'actor_id' => current_user.id }
  end

  def crm_edit_error(message, status)
    return render json: { error: message }, status: status if request.format.json?

    flash.now[:alert] = message
    render :show, status: status
  end

  def workspace
    @businesses = current_user.lead_intelligence_businesses.where(active: true)
    @business = params[:business].presence
    @keys = @businesses.pluck(:key)
    raise ActiveRecord::RecordNotFound if @business && !@keys.include?(@business)
    @keys &= [@business] if @business
    @manageable = current_user.lead_intelligence_memberships.joins(:business).where(role: %w[admin owner]).where(lead_intelligence_businesses: {key: @keys}).pluck('lead_intelligence_businesses.key')
    @scope = LeadIntelligence::WorkspaceLeads.visible_to(
      current_user, keys: @keys, assigned_keys: %w[index show outreach update export].include?(action_name) ? @manageable : []
    )
    @sources = current_user.lead_intelligence_sources.where(business: @keys).order(:name)
  end

  def authorize_business!(key, manage: false)
    raise ActiveRecord::RecordNotFound unless (manage ? @manageable : @keys).include?(key)
  end
  def pipeline_date(value)
    return unless value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value)
  rescue Date::Error
    nil
  end

  def load_lead
    @lead = @scope.find(params[:id])
    @business ||= @lead.business
  end
end
