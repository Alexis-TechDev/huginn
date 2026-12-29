module Api
  module V1
    module RevenueOS
      class OpportunitiesController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Discovery::Opportunity.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          if params[:status].present?
            scope = scope.where(status: params[:status].to_s)
          end
          if params[:min_score].present?
            scope = scope.where('score_total >= ?', params[:min_score].to_i)
          end

          opportunities = scope.order(score_total: :desc, created_at: :desc, id: :desc).limit(100)

          render json: {
            opportunities: opportunities.map { |opp| serialize_opportunity(opp) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          signal_text = params.require(:signal_text).to_s
          location_text = params[:location_text].presence&.to_s
          prospect_name = params[:prospect_name].presence&.to_s
          prospect_company = params[:prospect_company].presence&.to_s

          scored = ::RevenueOS::Discovery::LeadScorer.score(
            account: ctx.account,
            business: ctx.business,
            signal_text: signal_text,
            location_text: location_text,
            prospect_name: prospect_name,
            prospect_company: prospect_company
          )

          opportunity = ActiveRecord::Base.transaction do
            opp = ::RevenueOS::Discovery::Opportunity.create!(
              customer_account: ctx.account,
              business: ctx.business,
              created_by_user: current_user,
              source_channel: params.require(:source_channel).to_s,
              title: params.require(:title).to_s.strip,
              prospect_name: prospect_name,
              prospect_company: prospect_company,
              location_text: location_text,
              signal_text: signal_text,
              score_total: scored[:score_total],
              score_breakdown: scored[:score_breakdown],
              status: 'new'
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'opportunity.created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: opp,
              metadata: {
                source_channel: opp.source_channel,
                score_total: opp.score_total,
                status: opp.status
              },
              ip_address: request.remote_ip
            )

            opp
          end

          render json: { opportunity: serialize_opportunity(opportunity) }, status: 201
        end

        def qualify
          transition_status!('qualified', 'opportunity.qualified')
        end

        def disqualify
          transition_status!('disqualified', 'opportunity.disqualified')
        end

        private

        def transition_status!(target_status, audit_action)
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to review opportunities'
          end

          updated = ActiveRecord::Base.transaction do
            opp = ::RevenueOS::Discovery::Opportunity.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            unless opp.status == 'new'
              raise ArgumentError, "Opportunity is already #{opp.status} and cannot transition to #{target_status}"
            end

            opp.update!(
              status: target_status,
              reviewed_by_user: current_user,
              reviewed_at: Time.current
            )

            ::RevenueOS::AuditEvent.record!(
              action: audit_action,
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: opp,
              metadata: {
                score_total: opp.score_total,
                status: target_status
              },
              ip_address: request.remote_ip
            )

            opp
          end

          render json: { opportunity: serialize_opportunity(updated) }, status: 200
        end

        def resolve_workspace_context!
          ctx = ::RevenueOS::TenantContext.resolve(
            user: current_user,
            account_slug: params[:account_slug],
            business_key: params[:workspace_key]
          )
          raise ::RevenueOS::TenantContext::UnauthorizedError, 'Workspace access denied' unless ctx

          ::RevenueOS::Current.user = ctx.user
          ::RevenueOS::Current.account = ctx.account
          ::RevenueOS::Current.business = ctx.business
          ctx
        end

        def serialize_opportunity(opp)
          {
            id: opp.id,
            source_channel: opp.source_channel,
            title: opp.title,
            prospect_name: opp.prospect_name,
            prospect_company: opp.prospect_company,
            location_text: opp.location_text,
            signal_text: opp.signal_text,
            score_total: opp.score_total,
            score_breakdown: opp.score_breakdown,
            status: opp.status,
            reviewed_by_user_id: opp.reviewed_by_user_id,
            reviewed_at: opp.reviewed_at&.iso8601,
            created_at: opp.created_at&.iso8601
          }
        end
      end
    end
  end
end
