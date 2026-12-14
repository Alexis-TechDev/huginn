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
      display = entry.decision.merge('policy_revision' => entry.policy_revision, 'evidence' => source_evidence,
        'decided_at' => entry.created_at.iso8601(6))
      if entry.evidence.any? { |item| item['provenance'] == 'reviewer' || item['superseded'] }
        return display.merge('historical_status' => entry.decision['status'], 'status' => 'review',
          'relevance' => 'unresolved', 'market' => nil, 'reviewer_correction' => nil, 'reviewer_interpretations' => [],
          'reason' => 'Historical decision requires review because its reviewer interpretation was unaudited.')
      end

      # Compatibility with attributed corrections from the preceding checkpoint.
      display['reviewer_interpretations'] ||= [display['reviewer_correction']].compact
      display
    end

    def self.original_evidence(lead)
      entry = for_lead(lead).order(:id).first
      entry&.origin == 'discovery' ? entry.evidence : []
    end

    def self.corrections(lead)
      for_lead(lead).where(origin: 'reviewer').order(id: :desc).filter_map do |entry|
        correction = entry.decision['reviewer_correction']
        next unless entry.actor_id && correction && correction['source_url'] == lead.source_url &&
          correction['verification'] == 'reviewer_interpretation' &&
          correction['policy_revision'] == entry.policy_revision &&
          correction.values_at('dimension', 'observed_at', 'lead_version', 'reason').all?(&:present?) &&
          correction.dig('place', 'id').present?

        correction.merge('decision_id' => entry.id)
      end.uniq { |correction| correction['dimension'] }
    end
  end
end
