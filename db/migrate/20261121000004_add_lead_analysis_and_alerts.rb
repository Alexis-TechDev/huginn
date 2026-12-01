class AddLeadAnalysisAndAlerts < ActiveRecord::Migration[8.1]
  def change
    add_column :lead_intelligence_leads, :analysis_details, :json, default: {}, null: false
    add_column :lead_intelligence_leads, :alert_status, :json, default: {}, null: false
  end
end
