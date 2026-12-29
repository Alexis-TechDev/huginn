module Api
  module V1
    module RevenueOS
      class InvitationsController < BaseController
        def create
          ctx = resolve_account_context!
          target_business = nil
          if params[:business_key].present?
            target_business = LeadIntelligence::Business.find_by!(
              key: params[:business_key].to_s,
              customer_account_id: ctx.account.id
            )
          end

          issued = ::RevenueOS::InvitationService.invite!(
            actor: current_user,
            account: ctx.account,
            email: params.require(:email),
            account_role: params[:account_role].presence || 'member',
            business: target_business,
            workspace_role: params[:workspace_role].presence
          )
          invitation = issued[:invitation]

          ::RevenueOS::AuditEvent.record!(
            action: 'invitation.created',
            actor: current_user,
            account: ctx.account,
            business: target_business,
            target: invitation,
            metadata: {
              email: invitation.email,
              account_role: invitation.account_role,
              workspace_role: invitation.workspace_role,
              expires_at: invitation.expires_at.iso8601
            },
            ip_address: request.remote_ip
          )

          render json: {
            invitation: serialize_invitation(invitation),
            raw_token: issued[:raw_token]
          }, status: 201
        end

        def accept
          result = ::RevenueOS::InvitationService.accept!(
            raw_token: params.require(:raw_token),
            user: current_user
          )
          invitation = result.invitation

          ::RevenueOS::AuditEvent.record!(
            action: 'invitation.accepted',
            actor: current_user,
            account: invitation.customer_account,
            business: invitation.business,
            target: invitation,
            metadata: {
              account_role: result.account_membership.role,
              workspace_role: result.business_membership&.role
            },
            ip_address: request.remote_ip
          )

          render json: {
            invitation: serialize_invitation(invitation),
            account_membership: {
              customer_account_id: result.account_membership.customer_account_id,
              role: result.account_membership.role,
              status: result.account_membership.status
            },
            business_membership: result.business_membership && {
              business_id: result.business_membership.business_id,
              role: result.business_membership.role
            }
          }, status: 200
        end

        def destroy
          ctx = resolve_account_context!
          invitation = ctx.account.workspace_invitations.find(params[:id])
          revoked = ::RevenueOS::InvitationService.revoke!(actor: current_user, invitation: invitation)

          ::RevenueOS::AuditEvent.record!(
            action: 'invitation.revoked',
            actor: current_user,
            account: ctx.account,
            business: revoked.business,
            target: revoked,
            metadata: {
              email: revoked.email
            },
            ip_address: request.remote_ip
          )

          render json: { invitation: serialize_invitation(revoked) }, status: 200
        end

        private

        def serialize_invitation(inv)
          {
            id: inv.id,
            customer_account_id: inv.customer_account_id,
            business_id: inv.business_id,
            email: inv.email,
            account_role: inv.account_role,
            workspace_role: inv.workspace_role,
            status: inv.status,
            expires_at: inv.expires_at&.iso8601,
            accepted_at: inv.accepted_at&.iso8601
          }
        end
      end
    end
  end
end
