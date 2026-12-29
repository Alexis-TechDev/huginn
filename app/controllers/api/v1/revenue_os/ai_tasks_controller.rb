module Api
  module V1
    module RevenueOS
      class AiTasksController < BaseController
        def index
          ctx = resolve_workspace_context!
          runs = ::RevenueOS::AI::TaskRun
            .where(customer_account_id: ctx.account.id, business_id: ctx.business.id)
            .includes(:ai_worker_role)
            .order(created_at: :desc, id: :desc)
            .limit(50)

          render json: {
            ai_tasks: runs.map { |run| serialize_task_run(run) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          payload = params[:input_payload].is_a?(ActionController::Parameters) ? params[:input_payload].to_unsafe_h : {}

          task_run = ::RevenueOS::AI::TaskRunner.run_draft!(
            actor: current_user,
            account: ctx.account,
            business: ctx.business,
            worker_role_key: params.require(:worker_role_key),
            task_type: params.require(:task_type),
            input_payload: payload,
            ip_address: request.remote_ip
          )

          render json: { ai_task: serialize_task_run(task_run) }, status: 201
        end

        def approve
          review_with!('approve')
        end

        def reject
          review_with!('reject')
        end

        private

        def review_with!(decision)
          ctx = resolve_workspace_context!
          task_run = ::RevenueOS::AI::TaskRun.find_by!(
            id: params[:id],
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )

          reviewed = ::RevenueOS::AI::TaskRunner.review!(
            actor: current_user,
            task_run: task_run,
            decision: decision,
            ip_address: request.remote_ip
          )

          render json: { ai_task: serialize_task_run(reviewed) }, status: 200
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

        def serialize_task_run(run)
          {
            id: run.id,
            worker_role_key: run.ai_worker_role.key,
            task_type: run.task_type,
            status: run.status,
            autonomy_level_snapshot: run.autonomy_level_snapshot,
            input_payload: run.input_payload,
            brain_context_snapshot: run.brain_context_snapshot,
            draft_output: run.draft_output,
            requested_by_user_id: run.requested_by_user_id,
            approved_by_user_id: run.approved_by_user_id,
            reviewed_at: run.reviewed_at&.iso8601,
            created_at: run.created_at&.iso8601
          }
        end
      end
    end
  end
end
