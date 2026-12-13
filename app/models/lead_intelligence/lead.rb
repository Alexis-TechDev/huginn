module LeadIntelligence
  class Lead < ActiveRecord::Base
    self.table_name = 'lead_intelligence_leads'
    has_many :conversation_entries, class_name: "LeadIntelligence::ConversationEntry", foreign_key: :lead_id
    belongs_to :user
    belongs_to :business_record, class_name: 'LeadIntelligence::Business', foreign_key: :business, primary_key: :key, optional: true
    BUSINESSES = %w[devforge properties].freeze
    MAX_NOTE_BYTES = 4_000
    STATUSES = %w[new qualified contacted response_pending follow_up negotiating converted not_interested lost archived].freeze
    PIPELINE = {
      'new' => ['New Leads', %w[new]], 'qualified' => ['Qualified', %w[qualified]],
      'contacted' => ['Contacted', %w[contacted]], 'follow_up' => ['Follow-up', %w[follow_up response_pending]],
      'negotiating' => ['Negotiation', %w[negotiating]], 'converted' => ['Converted', %w[converted]],
      'lost' => ['Lost', %w[lost not_interested]]
    }.freeze
    validates :business_record, presence: true, unless: -> { BUSINESSES.include?(business) }
    validates :status, inclusion: { in: STATUSES }
    validates :source, :source_url, :content, :fingerprint, presence: true
    validates :fingerprint, uniqueness: { scope: :user_id }
    after_update :invalidate_communication_intents
    attr_accessor :communication_actor

    def crm_version
      updated_at.utc.iso8601(6)
    end

    def next_crm_timestamp
      [Time.current, updated_at + Rational(1, 1_000_000)].max
    end

    def invalidate_communication_intents
      return unless saved_change_to_response_draft? || saved_change_to_outreach_state? || saved_change_to_user_id? || saved_change_to_business?
      ids = [id]
      if outreach_state['stopped'] && outreach_state['email'].present?
        ids |= Lead.where(business:business).where("lower(outreach_state->>'email') = ?",outreach_state['email'].downcase).pluck(:id)
      end
      CommunicationGateway.cancel_scope!(CommunicationGateway::Intent.where(lead_id:ids),actor:communication_actor,reason:'lead_changed')
    end
    def assigned_reviewer
      return user unless outreach_state['reviewer_id']
      business_record.memberships.find_by(user_id:outreach_state['reviewer_id'],role:%w[owner admin])&.user || user
    end

    scope :active, -> { where.not(status: %w[archived lost not_interested]) }
  end
end
