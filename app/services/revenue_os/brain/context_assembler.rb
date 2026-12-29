module RevenueOS
  module Brain
    class ContextAssembler
      def self.build(account:, business:)
        return nil unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted? && account.operational?
        return nil unless business.is_a?(LeadIntelligence::Business) && business.persisted?
        return nil unless business.customer_account_id == account.id

        brain = RevenueOS::Brain::Profile.find_by(
          customer_account_id: account.id,
          business_id: business.id
        )

        unless brain
          return {
            profile: {
              industry: nil,
              summary: nil,
              target_market: nil,
              value_proposition: nil,
              brand_voice: nil,
              prohibited_claims: [],
              ai_autonomy_level: 'A1'
            },
            approved_entries: []
          }
        end

        approved_entries = brain.entries
          .approved
          .where(customer_account_id: account.id, business_id: business.id)
          .order(:category, :id)

        {
          profile: {
            industry: brain.industry,
            summary: brain.summary,
            target_market: brain.target_market,
            value_proposition: brain.value_proposition,
            brand_voice: brain.brand_voice,
            prohibited_claims: Array(brain.prohibited_claims),
            ai_autonomy_level: brain.ai_autonomy_level
          },
          approved_entries: approved_entries.map do |entry|
            {
              id: entry.id,
              category: entry.category,
              title: entry.title,
              content: entry.content,
              version: entry.version,
              approved_at: entry.approved_at&.iso8601
            }
          end
        }
      end
    end
  end
end
