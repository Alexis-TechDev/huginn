module LeadIntelligence
  class Reminder < ActiveRecord::Base
    self.table_name = 'lead_intelligence_reminders'
    belongs_to :lead, class_name: 'LeadIntelligence::Lead'
  end
end
