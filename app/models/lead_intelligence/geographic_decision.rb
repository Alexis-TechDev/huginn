module LeadIntelligence
  class GeographicDecision < ActiveRecord::Base
    self.table_name = 'lead_intelligence_geographic_decisions'

    def self.for_lead(lead)
      where(lead_id: lead.id, business: lead.business)
    end

    def self.record!(lead, assessment, origin:, actor: nil)
      for_lead(lead).create!(decision: assessment.decision, evidence: assessment.evidence,
        policy_revision: assessment.revision, origin: origin, actor_id: actor&.id, source_url: lead.source_url)
    end

    def self.summary(lead)
      entry = for_lead(lead).order(id: :desc).first
      return {'status' => 'unknown', 'reason' => 'No geographic assessment is recorded.'} unless entry

      source_evidence = entry.evidence.reject { |item| item['provenance'] == 'reviewer' }.map do |item|
        status = {'verified' => 'explicit_claim', 'inferred' => 'inferred_metadata'}.fetch(item['verification'], item['verification'])
        item.except('superseded').merge('verification' => status)
      end
      entry.decision.merge('policy_revision' => entry.policy_revision, 'evidence' => source_evidence)
    end

    def self.correction(lead)
      for_lead(lead).where(origin: 'reviewer').order(id: :desc).first&.decision&.fetch('reviewer_correction', nil)
    end
  end
end
