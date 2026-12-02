class LeadIntelligenceController < ApplicationController
  layout 'command_centre'
  before_action :workspace
  before_action :load_lead, only: [:show, :update, :analyze, :notify_lead, :outreach]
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
      @board_counts = @leads.unscope(:order).group(:status).count if @board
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
    @leads = @leads.includes(:business_record).page(params[:page]).per(25)
    @receivers = current_user.agents.where(type: 'Agents::LeadDiscoveryAgent').select { |a| @keys.include?(a.options['business']) || (@business.nil? && a.options['business'].blank? && (@keys & LeadIntelligence::Lead::BUSINESSES).size == 2) }
    @customer_sources = current_user.agents.where(type:'Agents::CustomerSourceAgent').select { |agent| @keys.include?(agent.options['business']) }
    collector_ids = @customer_sources.map(&:id) + @receivers.flat_map { |receiver| receiver.sources.pluck(:id) }
    @workflows = current_user.agents.where(id: collector_ids | @receivers.map(&:id))
    @providers = current_user.agents.where(type: 'Agents::OpenaiLlmAgent').order(:name)
    @collector_count = current_user.agents.where(id: collector_ids, disabled: false).count
    @selected_providers = @receivers.flat_map(&:providers).uniq
    @workflow_logs = AgentLog.where(agent_id: @workflows.select(:id)).includes(:agent).order(created_at: :desc).limit(15) if @section == 'Workflows'
    if @section == 'Intelligence'
      @analysis_history = @scope.where("analysis_details::jsonb ? 'method'").order(updated_at: :desc).limit(15)
    end
  end
  def show; end

  def outreach
    authorize_business!(@lead.business, manage: true)
    fields = params.require(:conversation).permit(:operation, :channel, :body, :reference)
    @lead.communication_actor = current_user
    raise ActiveRecord::RecordNotFound if @lead.user_id != current_user.id && fields[:operation] == 'assign'
    if fields[:operation] == 'send_email'
      LeadIntelligence::ApprovedEmail.deliver!(@lead, fields[:reference], actor:current_user)
    else
      LeadIntelligence::Outreach.record!(@lead, **fields.to_h.symbolize_keys)
    end
    notice = fields[:operation] == 'send_email' ? 'Approved intent recorded. External delivery is disabled.' : 'Conversation saved'
    redirect_to lead_intelligence_path(@lead, business: @lead.business, anchor: 'conversation'), notice: notice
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
    data = params.require(:lead)
    @lead.communication_actor = current_user
    @lead.with_lock do
      attrs = data.permit(:status, :next_follow_up_at)
      if data[:note].present?
        attrs[:review_notes] = @lead.review_notes + [{text: data[:note].to_s.strip.first(4000), at: Time.current.iso8601, by: current_user.username}]
      end
      if data[:approve] == '1'
        unless @lead.response_draft.present? && Digest::SHA256.hexdigest(@lead.response_draft) == data[:draft_digest]
          return redirect_to lead_intelligence_path(@lead), alert: 'Draft changed. Review it again.'
        end
        attrs[:approved_draft] = @lead.response_draft
        attrs[:approved_at] = Time.current
      end
      @lead.update!(attrs)
      if data[:approve] == '1' && LeadIntelligence::ApprovedEmail.snapshot(@lead)
        authorize_business!(@lead.business, manage:true)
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
    LeadIntelligence::Processor.analyze!(@lead)
    redirect_to lead_intelligence_path(@lead), notice: 'Analysis updated'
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
        rows << [lead.id, lead.business, lead.source, lead.source_url, lead.title, lead.author, lead.location, lead.score, lead.priority, lead.status, lead.created_at]
      end
    end
    send_data csv, filename: 'lead-intelligence.csv', type: 'text/csv'
  end
  def integration
    authorize_business!(@business, manage: true)
    case params.fetch(:operation)
    when 'providers'
      ids = [params[:primary], params[:fallback]].reject(&:blank?)
      receiver = current_user.agents.where(type: 'Agents::LeadDiscoveryAgent').find(params[:receiver])
      authorize_business!(receiver.options['business'], manage: true)
      receiver.update!(options: receiver.options.merge('provider_agent_ids' => ids))
    when 'probe'
      agent = current_user.agents.where(type: 'Agents::OpenaiLlmAgent').find(params[:provider])
      result = agent.chat_completion(messages: [{role: 'user', content: 'Return a JSON object with key ok and boolean value true.'}])
      raise 'Probe failed' unless JSON.parse(result.dig('choices', 0, 'message', 'content'))['ok'] == true
    when 'channels'
      membership = current_user.lead_intelligence_memberships.find_by!(business: @businesses.find_by!(key: @business))
      membership.update!(muted_channels: %w[email telegram] - Array(params[:enabled]))
    when 'telegram'
      raise 'Missing configuration' unless LeadIntelligence::Alerts.configured?(@business, 'telegram')
      LeadIntelligence::Alerts.telegram('DFS Lead Intelligence System internal notification test.', chat_id: LeadIntelligence::Alerts.destination(@business, 'telegram'))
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

  def workspace
    @businesses = current_user.lead_intelligence_businesses.where(active: true)
    @business = params[:business].presence
    @keys = @businesses.pluck(:key)
    raise ActiveRecord::RecordNotFound if @business && !@keys.include?(@business)
    @keys &= [@business] if @business
    @manageable = current_user.lead_intelligence_memberships.joins(:business).where(role: %w[admin owner]).where(lead_intelligence_businesses: {key: @keys}).pluck('lead_intelligence_businesses.key')
    @scope = current_user.lead_intelligence_leads.where(business: @keys)
    if %w[index show outreach update export].include?(action_name)
      assigned = LeadIntelligence::Lead.where(business:@manageable).where("outreach_state ->> 'reviewer_id' = ?", current_user.id.to_s)
      @scope = @scope.or(assigned)
    end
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
