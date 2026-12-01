class AddCommandCentre < ActiveRecord::Migration[8.1]
  def change
    add_column :lead_intelligence_leads, :review_notes, :json, default: [], null: false
    add_column :lead_intelligence_leads, :approved_draft, :text
    add_column :lead_intelligence_leads, :approved_at, :datetime
    add_column :lead_intelligence_sources, :scan_history, :json, default: [], null: false
    add_column :lead_intelligence_memberships, :muted_channels, :json, default: [], null: false
  end
end
