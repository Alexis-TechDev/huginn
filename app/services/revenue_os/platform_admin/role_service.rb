module RevenueOS
  module PlatformAdmin
    class RoleService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.grant!(actor:, target_user:, role:)
        unless active_role?(actor, 'super_admin')
          raise AuthorizationError, 'Active super_admin role is required to grant platform admin roles'
        end

        unless target_user.is_a?(User) && target_user.persisted?
          raise ArgumentError, 'target_user must be a persisted User'
        end

        ActiveRecord::Base.transaction do
          record = RevenueOS::PlatformAdmin::Role.create!(
            user: target_user,
            role: role.to_s,
            status: 'active',
            granted_by_user: actor
          )

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'platform_admin.role_granted',
            actor: actor,
            target: record,
            metadata: { target_user_id: target_user.id, role: record.role }
          )

          record
        end
      end

      def self.revoke!(actor:, role_record:)
        unless active_role?(actor, 'super_admin')
          raise AuthorizationError, 'Active super_admin role is required to revoke platform admin roles'
        end

        unless role_record.is_a?(RevenueOS::PlatformAdmin::Role) && role_record.persisted?
          raise ArgumentError, 'role_record must be a persisted Role'
        end

        ActiveRecord::Base.transaction do
          locked = RevenueOS::PlatformAdmin::Role.lock('FOR UPDATE').find(role_record.id)
          unless locked.status == 'active'
            raise InvalidStateError, "Platform admin role is already #{locked.status}"
          end

          if locked.role == 'super_admin'
            active_supers = RevenueOS::PlatformAdmin::Role.active.where(role: 'super_admin').order(:id).lock('FOR UPDATE').pluck(:id).size
            if active_supers <= 1
              raise InvalidStateError, 'Cannot revoke the last active super_admin role'
            end
          end

          locked.update!(
            status: 'revoked',
            revoked_by_user: actor,
            revoked_at: Time.current
          )

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'platform_admin.role_revoked',
            actor: actor,
            target: locked,
            metadata: { target_user_id: locked.user_id, role: locked.role }
          )

          locked
        end
      end

      def self.active_role?(user, *roles)
        return false unless user.is_a?(User) && user.persisted?

        RevenueOS::PlatformAdmin::Role.active.where(user_id: user.id, role: roles.flatten.map(&:to_s)).exists?
      end
    end
  end
end
