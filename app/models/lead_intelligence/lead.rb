module LeadIntelligence
  class Lead < ActiveRecord::Base
    self.table_name = 'lead_intelligence_leads'
    has_many :conversation_entries, class_name: "LeadIntelligence::ConversationEntry", foreign_key: :lead_id
    belongs_to :user
    belongs_to :business_record, class_name: 'LeadIntelligence::Business', foreign_key: :business, primary_key: :key, optional: true
    BUSINESSES = %w[devforge properties].freeze
    STATUSES = %w[new qualified contacted response_pending follow_up negotiating converted not_interested lost archived].freeze
    PIPELINE = {
      'new' => ['New Leads', %w[new]], 'qualified' => ['Qualified', %w[qualified]],
      'contacted' => ['Contacted', %w[contacted]], 'follow_up' => ['Follow-up', %w[follow_up response_pending]],
      'negotiating' => ['Negotiation', %w[negotiating]], 'converted' => ['Converted', %w[converted]],
      'lost' => ['Lost', %w[lost not_interested]]
    }.freeze
    validates :business, inclusion: { in: BUSINESSES }
    validates :status, inclusion: { in: STATUSES }
    validates :source, :source_url, :content, :fingerprint, presence: true
    validates :fingerprint, uniqueness: { scope: :user_id }
    def assigned_reviewer
      return user unless outreach_state['reviewer_id']
      business_record.memberships.find_by(user_id:outreach_state['reviewer_id'],role:%w[owner admin])&.user || user
    end

    scope :active, -> { where.not(status: %w[archived lost not_interested]) }
  end
end
