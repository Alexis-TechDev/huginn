module RevenueOS
  module PlatformAdmin
    class SupportSessionService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.create_session!(actor:, account:, target_user:, access_mode:, reason:, ttl_minutes: 30, ip_address: nil)
        unless RevenueOS::PlatformAdmin::RoleService.active_role?(actor, 'support_admin', 'super_admin')
          raise AuthorizationError, 'Active support_admin or super_admin role is required'
        end

        unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted?
          raise ArgumentError, 'account must be a persisted CustomerAccount'
        end

        unless target_user.is_a?(User) && target_user.persisted?
          raise ArgumentError, 'target_user must be a persisted User'
        end

        ttl = Integer(ttl_minutes)
        if ttl < 1 || ttl > RevenueOS::PlatformAdmin::SupportAccessSession::MAX_TTL_MINUTES
          raise InvalidStateError, "ttl_minutes must be between 1 and #{RevenueOS::PlatformAdmin::SupportAccessSession::MAX_TTL_MINUTES}"
        end

        unless user_belongs_to_account?(target_user, account)
          raise InvalidStateError, 'target_user does not belong to the specified customer account'
        end

        mode = access_mode.to_s
        clean_reason = reason.to_s.strip
        now = Time.current
        initial_status = mode == 'emergency_break_glass' ? 'active' : 'pending'
        activated_ts = initial_status == 'active' ? now : nil

        ActiveRecord::Base.transaction do
          record = RevenueOS::PlatformAdmin::SupportAccessSession.create!(
            customer_account: account,
            target_user: target_user,
            support_admin_user: actor,
            access_mode: mode,
            reason: clean_reason,
            status: initial_status,
            expires_at: now + ttl.minutes,
            activated_at: activated_ts
          )

          event_name = mode == 'emergency_break_glass' ? 'support_access.emergency_started' : 'support_access.requested'
          audit_meta = {
            access_mode: record.access_mode,
            status: record.status,
            target_user_id: record.target_user_id,
            support_admin_user_id: actor.id,
            expires_at: record.expires_at.iso8601
          }

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: event_name,
            actor: actor,
            customer_account: account,
            target: record,
            metadata: audit_meta
          )

          RevenueOS::AuditEvent.record!(
            action: event_name,
            actor: actor,
            account: account,
            target: record,
            metadata: audit_meta,
            ip_address: ip_address
          )

          record
        end
      end

      def self.approve_by_customer!(actor:, account:, session_record:, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.role == 'owner'
          raise AuthorizationError, 'Active customer account owner role is required to approve support access'
        end

        unless session_record.is_a?(RevenueOS::PlatformAdmin::SupportAccessSession) && session_record.persisted?
          raise ArgumentError, 'session_record must be a persisted SupportAccessSession'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::PlatformAdmin::SupportAccessSession.lock('FOR UPDATE').find(session_record.id)
          unless locked.customer_account_id == ctx.account.id
            raise AuthorizationError, 'Support access session does not belong to this customer account'
          end

          unless locked.access_mode == 'customer_consented' && locked.status == 'pending'
            raise InvalidStateError, "Only pending customer_consented sessions can be approved (current: #{locked.access_mode}/#{locked.status})"
          end

          unless locked.expires_at.future?
            locked.update!(status: 'expired')
            raise InvalidStateError, 'Support access session has expired'
          end

          locked.update!(
            status: 'active',
            approved_by_user: actor,
            activated_at: Time.current
          )

          audit_meta = {
            access_mode: locked.access_mode,
            status: locked.status,
            approved_by_user_id: actor.id,
            expires_at: locked.expires_at.iso8601
          }

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'support_access.approved',
            actor: actor,
            customer_account: ctx.account,
            target: locked,
            metadata: audit_meta
          )

          RevenueOS::AuditEvent.record!(
            action: 'support_access.approved',
            actor: actor,
            account: ctx.account,
            target: locked,
            metadata: audit_meta,
            ip_address: ip_address
          )

          locked
        end
      end

      def self.revoke!(actor:, session_record:, account: nil, ip_address: nil)
        unless session_record.is_a?(RevenueOS::PlatformAdmin::SupportAccessSession) && session_record.persisted?
          raise ArgumentError, 'session_record must be a persisted SupportAccessSession'
        end

        target_account = account || session_record.customer_account
        is_platform_admin = RevenueOS::PlatformAdmin::RoleService.active_role?(
          actor, 'support_admin', 'security_admin', 'super_admin'
        )
        customer_ctx = RevenueOS::TenantContext.resolve(user: actor, account: target_account)
        is_customer_owner = customer_ctx&.account_membership&.role == 'owner'

        unless is_platform_admin || is_customer_owner
          raise AuthorizationError, 'Platform admin or customer account owner role is required to revoke support access'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::PlatformAdmin::SupportAccessSession.lock('FOR UPDATE').find(session_record.id)
          if account.present? && locked.customer_account_id != account.id
            raise AuthorizationError, 'Support access session does not belong to this customer account'
          end

          if RevenueOS::PlatformAdmin::SupportAccessSession::TERMINAL_STATUSES.include?(locked.status)
            raise InvalidStateError, "Support access session is already #{locked.status}"
          end

          locked.update!(
            status: 'revoked',
            revoked_by_user: actor,
            revoked_at: Time.current
          )

          audit_meta = {
            access_mode: locked.access_mode,
            status: locked.status,
            revoked_by_user_id: actor.id
          }

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'support_access.revoked',
            actor: actor,
            customer_account: locked.customer_account,
            target: locked,
            metadata: audit_meta
          )

          RevenueOS::AuditEvent.record!(
            action: 'support_access.revoked',
            actor: actor,
            account: locked.customer_account,
            target: locked,
            metadata: audit_meta,
            ip_address: ip_address
          )

          locked
        end
      end

      private_class_method def self.user_belongs_to_account?(user, account)
        return true if account.owner_user_id == user.id

        RevenueOS::AccountMembership.active.where(customer_account_id: account.id, user_id: user.id).exists?
      end
    end
  end
end
