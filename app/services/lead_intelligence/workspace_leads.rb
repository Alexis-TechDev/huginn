module LeadIntelligence
  module WorkspaceLeads
    # CRM transactions acquire the business, membership and lead locks in that order.
    def self.membership(user, key, lock: false)
      businesses = Business.where(key: key, active: true)
      business = (lock ? businesses.lock : businesses).first
      return unless business

      memberships = user.lead_intelligence_memberships.where(business: business)
      (lock ? memberships.lock : memberships).first
    end

    def self.visible_to(user, keys:, assigned_keys:)
      owned = user.lead_intelligence_leads.where(business: keys)
      return owned if assigned_keys.empty?

      assigned = Lead.where(business: assigned_keys & keys)
        .where("outreach_state ->> 'reviewer_id' = ?", user.id.to_s)
      owned.or(assigned)
    end
  end
end
