module LeadIntelligence
  class AlertDelivery < ActiveRecord::Base
    self.table_name = 'lead_intelligence_alert_deliveries'
    belongs_to :lead, class_name: 'LeadIntelligence::Lead'
  end
end
