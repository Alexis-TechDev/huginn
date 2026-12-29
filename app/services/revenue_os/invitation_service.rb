require 'digest'
require 'securerandom'

module RevenueOS
  class InvitationService
    class AuthorizationError < StandardError; end
    class InvalidTokenError < StandardError; end

    AcceptResult = Data.define(:invitation, :account_membership, :business_membership)

    def self.digest(raw_token)
      Digest::SHA256.hexdigest(raw_token.to_s)
    end

    def self.invite!(actor:, account:, email:, account_role: 'member', business: nil, workspace_role: nil, ttl: 7.days)
      authorize_manager!(actor: actor, account: account)
      raise ArgumentError, 'ttl must be positive' unless ttl.respond_to?(:to_f) && ttl.to_f > 0

      raw_token = SecureRandom.urlsafe_base64(32)
      token_digest = digest(raw_token)

      invitation = ActiveRecord::Base.transaction do
        locked_account = RevenueOS::CustomerAccount.lock.find(account.id)
        authorize_manager!(actor: actor, account: locked_account)

        RevenueOS::WorkspaceInvitation.create!(
          customer_account: locked_account,
          business: business,
          invited_by_user: actor,
          email: email,
          account_role: account_role.to_s,
          workspace_role: workspace_role&.to_s,
          token_digest: token_digest,
          status: 'pending',
          expires_at: Time.current + ttl
        )
      end

      { invitation: invitation, raw_token: raw_token }
    end

    def self.accept!(raw_token:, user:)
      raise InvalidTokenError, 'Token is required' if raw_token.to_s.strip.empty?
      unless user.is_a?(User) && user.persisted? && user.active_for_authentication?
        raise AuthorizationError, 'User must be active'
      end

      token_digest = digest(raw_token)

      ActiveRecord::Base.transaction do
        invitation = RevenueOS::WorkspaceInvitation.lock('FOR UPDATE').find_by(token_digest: token_digest)
        raise InvalidTokenError, 'Invitation token is invalid' unless invitation
        raise InvalidTokenError, "Invitation is #{invitation.status}" unless invitation.status == 'pending'
        raise InvalidTokenError, 'Invitation has expired' unless invitation.expires_at > Time.current

        account = RevenueOS::CustomerAccount.lock.find_by(id: invitation.customer_account_id)
        raise AuthorizationError, 'Customer account is not operational' unless account&.operational?

        normalized_user_email = user.email.to_s.downcase.strip
        unless normalized_user_email == invitation.email
          raise AuthorizationError, 'Invitation email does not match accepting user'
        end

        target_business = nil
        if invitation.business_id.present?
          target_business = LeadIntelligence::Business.find_by(id: invitation.business_id)
          unless target_business && target_business.customer_account_id == account.id
            raise AuthorizationError, 'Invitation workspace does not belong to customer account'
          end
        end

        invitation.update!(
          status: 'accepted',
          accepted_at: Time.current,
          accepted_by_user: user
        )

        account_membership = RevenueOS::AccountMembership.lock.find_by(
          customer_account_id: account.id,
          user_id: user.id
        )
        if account_membership
          next_role = account_membership.role == 'owner' ? 'owner' : invitation.account_role
          account_membership.update!(role: next_role, status: 'active')
        else
          account_membership = RevenueOS::AccountMembership.create!(
            customer_account: account,
            user: user,
            role: invitation.account_role,
            status: 'active'
          )
        end

        business_membership = nil
        if target_business
          desired_role = invitation.workspace_role.presence || 'member'
          business_membership = LeadIntelligence::Membership.lock.find_by(
            business_id: target_business.id,
            user_id: user.id
          )
          if business_membership
            next_ws_role = business_membership.role == 'owner' ? 'owner' : desired_role
            business_membership.update!(role: next_ws_role)
          else
            business_membership = LeadIntelligence::Membership.create!(
              business: target_business,
              user: user,
              role: desired_role
            )
          end
        end

        AcceptResult.new(
          invitation: invitation,
          account_membership: account_membership,
          business_membership: business_membership
        )
      end
    end

    def self.revoke!(actor:, invitation:)
      unless invitation.is_a?(RevenueOS::WorkspaceInvitation) && invitation.persisted?
        raise InvalidTokenError, 'Invitation must be persisted'
      end

      account = invitation.customer_account
      authorize_manager!(actor: actor, account: account)

      ActiveRecord::Base.transaction do
        locked_account = RevenueOS::CustomerAccount.lock.find(account.id)
        authorize_manager!(actor: actor, account: locked_account)

        locked_invitation = RevenueOS::WorkspaceInvitation.lock('FOR UPDATE').find(invitation.id)
        unless locked_invitation.customer_account_id == locked_account.id
          raise AuthorizationError, 'Invitation does not belong to customer account'
        end
        raise InvalidTokenError, "Cannot revoke #{locked_invitation.status} invitation" unless locked_invitation.status == 'pending'

        locked_invitation.update!(status: 'revoked')
        locked_invitation
      end
    end

    private_class_method def self.authorize_manager!(actor:, account:)
      unless actor.is_a?(User) && actor.persisted? && actor.active_for_authentication?
        raise AuthorizationError, 'Actor must be an active user'
      end

      unless account.is_a?(RevenueOS::CustomerAccount) && account.persisted? && account.operational?
        raise AuthorizationError, 'Customer account must be operational'
      end

      membership = RevenueOS::AccountMembership.active.find_by(
        customer_account_id: account.id,
        user_id: actor.id
      )
      unless membership&.can_manage_account?
        raise AuthorizationError, 'Actor is not authorized to manage invitations for this account'
      end
    end
  end
end
