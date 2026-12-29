module Api
  module V1
    module RevenueOS
      class BrainsController < BaseController
        def show
          ctx = resolve_workspace_context!
          brain = ::RevenueOS::Brain::Profile.find_by(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          entries = brain ? brain.entries.order(:id).map { |e| serialize_entry(e) } : []

          render json: {
            profile: brain ? serialize_profile(brain) : nil,
            entries: entries,
            approved_context: ::RevenueOS::Brain::ContextAssembler.build(
              account: ctx.account,
              business: ctx.business
            )
          }, status: 200
        end

        def update
          ctx = resolve_workspace_context!
          require_brain_manager!(ctx)

          brain = ::RevenueOS::Brain::Profile.find_or_initialize_by(
            customer_account: ctx.account,
            business: ctx.business
          )
          permitted = profile_params
          brain.assign_attributes(permitted)
          brain.updated_by_user = current_user
          brain.save!

          ::RevenueOS::AuditEvent.record!(
            action: 'brain.profile_updated',
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            target: brain,
            metadata: {
              ai_autonomy_level: brain.ai_autonomy_level,
              industry: brain.industry
            },
            ip_address: request.remote_ip
          )

          render json: { profile: serialize_profile(brain) }, status: 200
        end

        def create_entry
          ctx = resolve_workspace_context!
          require_brain_manager!(ctx)

          entry = ActiveRecord::Base.transaction do
            brain = ::RevenueOS::Brain::Profile.find_or_create_by!(
              customer_account: ctx.account,
              business: ctx.business
            )
            brain.entries.create!(
              customer_account: ctx.account,
              business: ctx.business,
              category: params.require(:category).to_s,
              title: params.require(:title).to_s.strip,
              content: params.require(:content).to_s,
              status: 'draft',
              version: 1,
              created_by_user: current_user
            )
          end

          ::RevenueOS::AuditEvent.record!(
            action: 'brain.entry_created',
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            target: entry,
            metadata: {
              category: entry.category,
              title: entry.title,
              status: entry.status
            },
            ip_address: request.remote_ip
          )

          render json: { entry: serialize_entry(entry) }, status: 201
        end

        def approve_entry
          ctx = resolve_workspace_context!
          require_brain_manager!(ctx)

          approved = ActiveRecord::Base.transaction do
            entry = ::RevenueOS::Brain::Entry.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            unless entry.status == 'draft'
              raise ArgumentError, "Only draft entries can be approved (current status: #{entry.status})"
            end

            entry.update!(
              status: 'approved',
              approved_by_user: current_user,
              approved_at: Time.current
            )
            entry
          end

          ::RevenueOS::AuditEvent.record!(
            action: 'brain.entry_approved',
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            target: approved,
            metadata: {
              category: approved.category,
              title: approved.title,
              version: approved.version
            },
            ip_address: request.remote_ip
          )

          render json: { entry: serialize_entry(approved) }, status: 200
        end

        private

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

        def require_brain_manager!(ctx)
          allowed = ctx.account_membership.can_manage_account? || ctx.business_membership.can_manage_sources?
          raise ::RevenueOS::TenantContext::UnauthorizedError, 'Manager role required to modify Business Brain' unless allowed
        end

        def profile_params
          params.permit(
            :industry,
            :summary,
            :target_market,
            :value_proposition,
            :brand_voice,
            :ai_autonomy_level,
            prohibited_claims: []
          )
        end

        def serialize_profile(brain)
          {
            id: brain.id,
            industry: brain.industry,
            summary: brain.summary,
            target_market: brain.target_market,
            value_proposition: brain.value_proposition,
            brand_voice: brain.brand_voice,
            prohibited_claims: Array(brain.prohibited_claims),
            ai_autonomy_level: brain.ai_autonomy_level,
            updated_at: brain.updated_at&.iso8601
          }
        end

        def serialize_entry(entry)
          {
            id: entry.id,
            category: entry.category,
            title: entry.title,
            content: entry.content,
            status: entry.status,
            version: entry.version,
            approved_by_user_id: entry.approved_by_user_id,
            approved_at: entry.approved_at&.iso8601
          }
        end
      end
    end
  end
end
