module RevenueOS
  module AI
    class TaskRunner
      class AuthorizationError < StandardError; end
      class AutonomyDisabledError < AuthorizationError; end
      class AutonomyInsufficientError < AuthorizationError; end
      class InvalidStateError < StandardError; end

      LEVEL_RANK = {
        'A0' => 0,
        'A1' => 1,
        'A2' => 2,
        'A3' => 3,
        'A4' => 4,
        'A5' => 5
      }.freeze

      def self.run_draft!(actor:, account:, business:, worker_role_key:, task_type:, input_payload: {}, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        raise AuthorizationError, 'Actor is not authorized for this workspace' unless ctx

        role = RevenueOS::AI::WorkerRole.active.find_by(key: worker_role_key.to_s)
        raise ActiveRecord::RecordNotFound, "Active AI worker role '#{worker_role_key}' not found" unless role

        brain_ctx = RevenueOS::Brain::ContextAssembler.build(account: ctx.account, business: ctx.business)
        raise AuthorizationError, 'Unable to assemble workspace Business Brain context' unless brain_ctx

        workspace_level = brain_ctx.dig(:profile, :ai_autonomy_level).to_s.presence || 'A1'
        if workspace_level == 'A0'
          raise AutonomyDisabledError, 'AI execution is disabled (A0) for this workspace'
        end

        if LEVEL_RANK.fetch(workspace_level, 0) < LEVEL_RANK.fetch(role.min_autonomy_level, 99)
          raise AutonomyInsufficientError,
            "Workspace autonomy #{workspace_level} is below role '#{role.key}' minimum #{role.min_autonomy_level}"
        end

        clean_task_type = task_type.to_s.strip
        raise ArgumentError, 'task_type is required' if clean_task_type.empty?

        safe_input = input_payload.is_a?(Hash) ? input_payload : {}
        approved_entries = Array(brain_ctx[:approved_entries])
        draft_output = {
          mode: 'draft_simulation',
          worker_role: role.key,
          department: role.department,
          task_type: clean_task_type,
          autonomy_level: workspace_level,
          grounded_entry_ids: approved_entries.map { |e| e[:id] },
          prohibited_claims_checked: Array(brain_ctx.dig(:profile, :prohibited_claims)),
          summary: "Draft #{clean_task_type} prepared by #{role.name} using #{approved_entries.size} approved Business Brain entries (draft-only; no external actions executed)."
        }

        ActiveRecord::Base.transaction do
          task_run = RevenueOS::AI::TaskRun.create!(
            customer_account: ctx.account,
            business: ctx.business,
            ai_worker_role: role,
            requested_by_user: actor,
            task_type: clean_task_type,
            status: 'awaiting_approval',
            autonomy_level_snapshot: workspace_level,
            input_payload: safe_input,
            brain_context_snapshot: brain_ctx,
            draft_output: draft_output
          )

          RevenueOS::AuditEvent.record!(
            action: 'ai_task.draft_created',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: task_run,
            metadata: {
              worker_role: role.key,
              task_type: clean_task_type,
              autonomy_level: workspace_level,
              grounded_entry_count: approved_entries.size
            },
            ip_address: ip_address
          )

          task_run
        end
      end

      def self.review!(actor:, task_run:, decision:, ip_address: nil)
        raise ArgumentError, 'task_run must be a persisted TaskRun' unless task_run.is_a?(RevenueOS::AI::TaskRun) && task_run.persisted?

        decision_str = decision.to_s
        unless %w[approve reject].include?(decision_str)
          raise ArgumentError, "Unsupported review decision '#{decision_str}' (must be 'approve' or 'reject')"
        end

        ctx = RevenueOS::TenantContext.resolve(
          user: actor,
          account: task_run.customer_account,
          business: task_run.business
        )
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to review AI task runs'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::AI::TaskRun.lock('FOR UPDATE').find(task_run.id)
          unless locked.status == 'awaiting_approval'
            raise InvalidStateError, "TaskRun is already #{locked.status}"
          end

          next_status = decision_str == 'approve' ? 'approved' : 'rejected'
          locked.update!(
            status: next_status,
            approved_by_user: actor,
            reviewed_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: "ai_task.#{next_status}",
            actor: actor,
            account: locked.customer_account,
            business: locked.business,
            target: locked,
            metadata: {
              worker_role_id: locked.ai_worker_role_id,
              task_type: locked.task_type,
              status: next_status
            },
            ip_address: ip_address
          )

          locked
        end
      end
    end
  end
end
