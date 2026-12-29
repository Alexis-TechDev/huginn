module RevenueOS
  module Discovery
    class LeadScorer
      MAX_SCORE = 95

      INTENT_TERMS = %w[
        rfp
        quote
        proposal
        budget
        purchase
        buy
        hire
        hiring
        need
        contract
        vendor
        pricing
        demo
        surveyor
        consultant
      ].freeze

      URGENCY_PHRASES = [
        'urgent',
        'urgently',
        'immediately',
        'asap',
        'this week',
        'this month',
        'deadline',
        'today',
        'tomorrow'
      ].freeze

      STOPWORDS = %w[
        that this with from have will your their about there which would could should
        looking need want into over under more than very just also only some such
      ].freeze

      def self.score(account:, business:, signal_text:, location_text: nil, prospect_name: nil, prospect_company: nil)
        brain_ctx = RevenueOS::Brain::ContextAssembler.build(account: account, business: business)
        raise ArgumentError, 'Unable to resolve workspace Business Brain context' unless brain_ctx

        normalized_signal = normalize_text(signal_text)
        signal_tokens = extract_tokens(normalized_signal, min_len: 4)
        approved_entries = Array(brain_ctx[:approved_entries])
        profile = brain_ctx[:profile] || {}

        commercial_intent = score_commercial_intent(normalized_signal)
        icp_alignment = score_icp_alignment(signal_tokens, profile, approved_entries)
        geographic_fit = score_geographic_fit(location_text, profile[:target_market])
        urgency = score_urgency(normalized_signal)
        completeness = score_completeness(prospect_name, prospect_company, location_text)

        score_total = commercial_intent + icp_alignment + geographic_fit + urgency + completeness

        {
          score_total: score_total,
          score_breakdown: {
            commercial_intent: commercial_intent,
            icp_alignment: icp_alignment,
            geographic_fit: geographic_fit,
            urgency: urgency,
            completeness: completeness,
            max_score: MAX_SCORE,
            brain_entries_used: approved_entries.size
          }
        }
      end

      private_class_method def self.normalize_text(text)
        text.to_s.downcase.gsub(/[^a-z0-9\s]+/, ' ').gsub(/\s+/, ' ').strip
      end

      private_class_method def self.extract_tokens(normalized_text, min_len: 4)
        normalized_text.split(' ').select { |t| t.length >= min_len && !STOPWORDS.include?(t) }.uniq
      end

      private_class_method def self.score_commercial_intent(normalized_signal)
        return 0 if normalized_signal.empty?

        hits = INTENT_TERMS.count { |term| normalized_signal.match?(/\b#{Regexp.escape(term)}\b/) }
        hits += 1 if normalized_signal.include?('looking for')
        [hits * 6, 30].min
      end

      private_class_method def self.score_icp_alignment(signal_tokens, profile, approved_entries)
        return 0 if signal_tokens.empty?

        brain_corpus = [
          profile[:industry],
          profile[:target_market],
          profile[:value_proposition],
          *approved_entries.flat_map { |e| [e[:title], e[:content]] }
        ].compact.join(' ')

        brain_tokens = extract_tokens(normalize_text(brain_corpus), min_len: 4)
        return 0 if brain_tokens.empty?

        overlap = (signal_tokens & brain_tokens).size
        [overlap * 5, 25].min
      end

      private_class_method def self.score_geographic_fit(location_text, target_market)
        loc = normalize_text(location_text)
        return 0 if loc.empty?

        market = normalize_text(target_market)
        return 8 if market.empty?

        loc_tokens = loc.split(' ').select { |t| t.length >= 3 }.uniq
        market_tokens = market.split(' ').select { |t| t.length >= 3 }.uniq
        return 20 if (loc_tokens & market_tokens).any?

        4
      end

      private_class_method def self.score_urgency(normalized_signal)
        return 0 if normalized_signal.empty?

        hits = URGENCY_PHRASES.count { |phrase| normalized_signal.match?(/\b#{Regexp.escape(phrase)}\b/) }
        [hits * 5, 10].min
      end

      private_class_method def self.score_completeness(prospect_name, prospect_company, location_text)
        pts = 0
        pts += 4 unless prospect_name.to_s.strip.empty?
        pts += 3 unless prospect_company.to_s.strip.empty?
        pts += 3 unless location_text.to_s.strip.empty?
        pts
      end
    end
  end
end
