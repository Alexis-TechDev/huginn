class WorkspaceController < ApplicationController
  before_action :prevent_caching, prepend: true

  content_security_policy only: :show do |policy|
    policy.default_src :none
    policy.script_src :self
    policy.style_src :self
    policy.img_src :self
    policy.connect_src :self
    policy.object_src :none
    policy.frame_ancestors :none
    policy.base_uri :none
    policy.form_action :self
  end

  def show
    render layout: false
  end

  def overview
    businesses = current_user.lead_intelligence_businesses.where(active: true).order(:name).pluck(:key, :name)
    selected = params[:business].presence || businesses.first&.first
    return render json: { error: 'workspace_forbidden' }, status: :forbidden if selected && businesses.none? { |key, _| key == selected }

    managed = current_user.lead_intelligence_memberships.where(role: %w[owner admin]).joins(:business)
      .pluck('lead_intelligence_businesses.key')
    render json: {
      username: current_user.username,
      workspaces: businesses.map { |key, name| { key: key, name: name, can_manage_geography: current_user.admin? || managed.include?(key) } },
      selected: selected,
      overview: selected && summary(selected)
    }
  end

  private

  def prevent_caching
    response.headers['Cache-Control'] = 'no-store'
  end

  def summary(key)
    manages = current_user.lead_intelligence_memberships.joins(:business)
      .where(role: %w[owner admin], lead_intelligence_businesses: { key: key }).exists?
    leads = LeadIntelligence::WorkspaceLeads.visible_to(current_user, keys: [key], assigned_keys: manages ? [key] : [])
    priorities = leads.group(:priority).count
    {
      total: priorities.values.sum,
      hot: priorities.fetch('hot', 0),
      warm: priorities.fetch('warm', 0),
      followups: leads.where.not(next_follow_up_at: nil).count,
      recent: leads.order(created_at: :desc, id: :desc).limit(8)
        .pluck(:id, :title, :source, :priority, :score, :status).map do |id, title, source, priority, score, status|
          { title: title, source: source, priority: priority, score: score, status: status,
            path: lead_intelligence_path(id, business: key) }
        end
    }
  end
end
