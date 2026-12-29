module RevenueOS
  module Ads
    class SpendGuardService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.launch!(actor:, account:, business:, ad_campaign:, idempotency_key:, expected_approval_version:, explicit_human_approval: false, ip_address: nil)
        ctx = authorize_manager!(actor: actor, account: account, business: business)
        verify_campaign_scope!(ad_campaign, ctx)

        ActiveRecord::Base.transaction do
          # Canonical lock order: BudgetAllocation -> BudgetReservation (inside SpendingGuard) -> AdCampaign
          RevenueOS::Finance::BudgetAllocation.lock('FOR UPDATE').find(ad_campaign.budget_allocation_id)
          locked_campaign = RevenueOS::Ads::AdCampaign.lock('FOR UPDATE').find(ad_campaign.id)
          verify_campaign_scope!(locked_campaign, ctx)

          unless locked_campaign.status == 'draft'
            raise InvalidStateError, "Only draft ad campaigns can be launched (current status: #{locked_campaign.status})"
          end

          unless locked_campaign.ad_account&.status == 'connected'
            raise InvalidStateError, "Ad account must be connected to launch campaign (current status: #{locked_campaign.ad_account&.status})"
          end

          reservation = RevenueOS::Finance::SpendingGuard.reserve!(
            budget: locked_campaign.budget_allocation,
            amount_minor: locked_campaign.total_budget_minor,
            idempotency_key: idempotency_key,
            expected_approval_version: expected_approval_version,
            explicit_human_approval: explicit_human_approval
          )

          locked_campaign.update!(
            budget_reservation: reservation,
            status: 'active',
            launched_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'ads.campaign_launched',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: locked_campaign,
            metadata: {
              ad_account_id: locked_campaign.ad_account_id,
              budget_allocation_id: locked_campaign.budget_allocation_id,
              budget_reservation_id: reservation.id,
              amount_minor: locked_campaign.total_budget_minor,
              currency: locked_campaign.currency,
              idempotency_key: idempotency_key.to_s.strip
            },
            ip_address: ip_address
          )

          locked_campaign
        end
      end

      def self.reconcile_spend!(actor:, account:, business:, ad_campaign:, idempotency_key:, commit_spend: true, ip_address: nil)
        ctx = authorize_manager!(actor: actor, account: account, business: business)
        verify_campaign_scope!(ad_campaign, ctx)

        clean_key = idempotency_key.to_s.strip
        raise ArgumentError, 'idempotency_key is required' if clean_key.empty?

        ActiveRecord::Base.transaction do
          # Canonical lock order: BudgetAllocation -> BudgetReservation (inside SpendingGuard) -> AdCampaign
          RevenueOS::Finance::BudgetAllocation.lock('FOR UPDATE').find(ad_campaign.budget_allocation_id)
          locked_campaign = RevenueOS::Ads::AdCampaign.lock('FOR UPDATE').find(ad_campaign.id)
          verify_campaign_scope!(locked_campaign, ctx)

          unless locked_campaign.status.in?(%w[active paused])
            raise InvalidStateError, "Only active or paused ad campaigns can be reconciled (current status: #{locked_campaign.status})"
          end

          reservation = locked_campaign.budget_reservation
          raise InvalidStateError, 'Ad campaign has no budget reservation to reconcile' unless reservation.present?

          if commit_spend
            committed = RevenueOS::Finance::SpendingGuard.commit!(reservation: reservation)
            locked_campaign.update!(
              spent_minor: committed.amount_minor,
              status: 'completed',
              completed_at: Time.current
            )

            RevenueOS::AuditEvent.record!(
              action: 'ads.spend_reconciled',
              actor: actor,
              account: ctx.account,
              business: ctx.business,
              target: locked_campaign,
              metadata: {
                budget_allocation_id: locked_campaign.budget_allocation_id,
                budget_reservation_id: committed.id,
                spent_minor: committed.amount_minor,
                currency: locked_campaign.currency,
                idempotency_key: clean_key
              },
              ip_address: ip_address
            )
          else
            released = RevenueOS::Finance::SpendingGuard.release!(reservation: reservation)
            locked_campaign.update!(
              status: 'completed',
              completed_at: Time.current
            )

            RevenueOS::AuditEvent.record!(
              action: 'ads.spend_released',
              actor: actor,
              account: ctx.account,
              business: ctx.business,
              target: locked_campaign,
              metadata: {
                budget_allocation_id: locked_campaign.budget_allocation_id,
                budget_reservation_id: released.id,
                released_minor: released.amount_minor,
                currency: locked_campaign.currency,
                idempotency_key: clean_key
              },
              ip_address: ip_address
            )
          end

          locked_campaign
        end
      end

      private_class_method def self.authorize_manager!(actor:, account:, business:)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required for paid acquisition spend operations'
        end

        ctx
      end

      private_class_method def self.verify_campaign_scope!(ad_campaign, ctx)
        unless ad_campaign.is_a?(RevenueOS::Ads::AdCampaign) && ad_campaign.persisted?
          raise ArgumentError, 'ad_campaign must be a persisted AdCampaign'
        end

        unless ad_campaign.customer_account_id == ctx.account.id && ad_campaign.business_id == ctx.business.id
          raise InvalidStateError, 'Ad campaign does not belong to the specified workspace'
        end
      end
    end
  end
end
