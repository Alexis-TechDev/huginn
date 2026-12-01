module LeadIntelligence
  class ConversationEntry < ActiveRecord::Base
    self.table_name = 'lead_conversation_entries'
    belongs_to :lead, class_name: 'LeadIntelligence::Lead'
    CHANNELS = %w[email linkedin messenger instagram x manual].freeze
    validates :channel, inclusion: {in: CHANNELS}
    validates :reference, presence: true, length: {maximum: 250}
    validates :body, presence: true, length: {maximum: 8000}
  end
end
