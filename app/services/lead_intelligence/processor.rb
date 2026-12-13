require 'digest'
require 'json'
require 'net/http'
require 'uri'
module LeadIntelligence
  class Processor
    def self.ingest!(user:, business:, source:, source_url:, content:, title: nil, author: nil, location: nil, published_at: nil)
      raise ArgumentError, 'Invalid business' unless user.lead_intelligence_businesses.exists?(active: true, key: business)
      payload = {url: source_url, content: content, title: title, author: author, location: location, published_at: published_at}
      conversation = Conversation.new(payload)
      result = Discovery.ingest(user: user, business: business, source: source, payload: payload,
                                filters: IntentFilters.new, providers: Agents::LeadDiscoveryAgent.providers_for(user,business))
      raise ArgumentError, 'No qualified request for this business' unless %i[created duplicate].include?(result)
      user.lead_intelligence_leads.where(business:business).find_by!(fingerprint: conversation.fingerprints_for(business))
    end
    def self.analysis_attributes(lead)
      conversation = Conversation.new(url: lead.source_url, title: lead.title, content: lead.content, location: lead.location)
      rules = Classifier.call(conversation, businesses: [lead.business]) ||
        { business: lead.business, score: 0, intent: 'unclear', ai_explanation: 'No current qualifying customer request.', response_draft: '' }
      providers = Agents::LeadDiscoveryAgent.providers_for(lead.user, lead.business)
      result = ProviderAnalysis.call(conversation, rules, ProviderAnalysis.local_providers(providers), fallback: false)
      details = result.fetch(:analysis_details).merge(lead.analysis_details.slice('facebook'))
      result.slice(:score, :intent, :ai_explanation, :response_draft).merge(
        analysis_details: details, priority: priority_for(result.fetch(:score))
      )
    end
    def self.priority_for(score)
      case score
      when 80..100 then 'hot'
      when 50...80 then 'warm'
      when 20...50 then 'cold'
      else 'irrelevant'
      end
    end
    def self.notify!(lead)
      Alerts.deliver(lead)
    end
  end
end
