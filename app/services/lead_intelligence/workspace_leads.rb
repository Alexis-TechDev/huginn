module LeadIntelligence
  module WorkspaceLeads
    def self.visible_to(user, keys:, assigned_keys:)
      owned = user.lead_intelligence_leads.where(business: keys)
      return owned if assigned_keys.empty?

      assigned = Lead.where(business: assigned_keys & keys)
        .where("outreach_state ->> 'reviewer_id' = ?", user.id.to_s)
      owned.or(assigned)
    end
  end
end
