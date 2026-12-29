module RevenueOS
  module Intelligence
    class MetricsService
      class AuthorizationError < StandardError; end

      OPEN_DEAL_STAGES = %w[discovery proposal negotiation].freeze
      CURRENCY = 'NGN'.freeze

      def self.compute(account:, business:)
        unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?
          raise ArgumentError, 'account must be a persisted CustomerAccount'
        end
        unless business.is_a?(LeadIntelligence::Business) && business.persisted?
          raise ArgumentError, 'business must be a persisted Business'
        end

        unless business.customer_account_id == account.id
          raise AuthorizationError, 'Workspace does not belong to the specified customer account'
        end
        unless account.operational?
          raise AuthorizationError, 'Customer account is not operational'
        end

        scope = { customer_account_id: account.id, business_id: business.id }

        opp_scope = RevenueOS::Discovery::Opportunity.where(scope)
        opp_counts_by_status = opp_scope.group(:status).count
        opportunities_total = opp_counts_by_status.values.sum
        opportunities_qualified = opp_counts_by_status.fetch('qualified', 0)
        opportunities_converted = opp_counts_by_status.fetch('converted', 0)

        deal_scope = RevenueOS::Sales::Deal.where(scope)
        deal_counts_by_stage = deal_scope.group(:stage).count
        deals_total = deal_counts_by_stage.values.sum
        deals_open = OPEN_DEAL_STAGES.sum { |st| deal_counts_by_stage.fetch(st, 0) }
        deals_won = deal_counts_by_stage.fetch('won', 0)
        deals_lost = deal_counts_by_stage.fetch('lost', 0)

        open_pipeline_minor = deal_scope.where(stage: OPEN_DEAL_STAGES).sum(:value_minor).to_i
        won_revenue_minor = deal_scope.where(stage: 'won').sum(:value_minor).to_i

        closed_deals = deals_won + deals_lost
        win_rate_pct = closed_deals > 0 ? ((deals_won.to_f / closed_deals) * 100.0).round(2) : 0.0

        ad_scope = RevenueOS::Ads::AdCampaign.where(scope)
        ad_campaigns_total = ad_scope.count
        ad_campaigns_active = ad_scope.where(status: 'active').count
        total_ad_spend_minor = ad_scope.sum(:spent_minor).to_i

        cac_minor = (deals_won > 0 && total_ad_spend_minor > 0) ? (total_ad_spend_minor / deals_won).to_i : nil
        roas_ratio = total_ad_spend_minor > 0 ? (won_revenue_minor.to_f / total_ad_spend_minor).round(2) : nil

        attribution_by_channel = opp_scope.group(:source_channel).count.sort_by { |k, _| k.to_s }.to_h

        highlights = build_highlights(
          won_revenue_minor: won_revenue_minor,
          open_pipeline_minor: open_pipeline_minor,
          deals_won: deals_won,
          deals_open: deals_open,
          closed_deals: closed_deals,
          win_rate_pct: win_rate_pct,
          total_ad_spend_minor: total_ad_spend_minor,
          cac_minor: cac_minor,
          roas_ratio: roas_ratio
        )

        {
          pipeline: {
            opportunities_total: opportunities_total,
            opportunities_qualified: opportunities_qualified,
            opportunities_converted: opportunities_converted,
            deals_total: deals_total,
            deals_open: deals_open,
            deals_won: deals_won,
            deals_lost: deals_lost,
            open_pipeline_minor: open_pipeline_minor,
            won_revenue_minor: won_revenue_minor,
            win_rate_pct: win_rate_pct
          },
          acquisition: {
            ad_campaigns_total: ad_campaigns_total,
            ad_campaigns_active: ad_campaigns_active,
            total_ad_spend_minor: total_ad_spend_minor,
            cac_minor: cac_minor,
            roas_ratio: roas_ratio
          },
          attribution_by_channel: attribution_by_channel,
          briefing: {
            currency: CURRENCY,
            highlights: highlights,
            generated_at: Time.current.utc.iso8601
          }
        }
      end

      private_class_method def self.format_ngn(minor)
        format('NGN %.2f', minor.to_i / 100.0)
      end

      private_class_method def self.build_highlights(
        won_revenue_minor:, open_pipeline_minor:, deals_won:, deals_open:,
        closed_deals:, win_rate_pct:, total_ad_spend_minor:, cac_minor:, roas_ratio:
      )
        lines = []
        lines << if deals_won > 0
                   "Won revenue totals #{format_ngn(won_revenue_minor)} across #{deals_won} won deal(s)."
                 else
                   'No won deals recorded yet for this workspace.'
                 end

        lines << "Open pipeline stands at #{format_ngn(open_pipeline_minor)} across #{deals_open} open deal(s)."

        lines << if closed_deals > 0
                   "Closed-deal win rate is #{win_rate_pct}% (#{deals_won} won / #{closed_deals} closed)."
                 else
                   'Win rate is 0.0% with no closed deals yet.'
                 end

        lines << if total_ad_spend_minor > 0
                   cac_text = cac_minor ? format_ngn(cac_minor) : 'N/A (no won deals)'
                   "Reconciled ad spend is #{format_ngn(total_ad_spend_minor)} with ROAS #{roas_ratio}x and CAC #{cac_text}."
                 else
                   'No reconciled paid acquisition spend recorded yet.'
                 end

        lines
      end
    end
  end
end
