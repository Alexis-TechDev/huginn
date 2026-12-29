# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 2.2:
# Multi-business workspace provisioning, generalized Business keys,
# WorkspaceInvitation token hygiene, authorization, and cross-account isolation.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'digest'
require 'securerandom'

passed = 0
failed = 0

def run_check(label)
  ok = yield
  if ok
    puts "PASS: #{label}"
    1
  else
    puts "FAIL: #{label}"
    0
  end
rescue => e
  puts "FAIL: #{label} — #{e.class}: #{e.message}"
  0
end

def expect_error(error_class)
  yield
  false
rescue error_class
  true
end

def create_test_user!(tag, email: nil)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: email || "s22_#{tag}_#{suffix}@example.test",
    username: "s22_#{tag}_#{suffix}",
    password: 'StrongTestPassword!2026',
    password_confirmation: 'StrongTestPassword!2026'
  )
  u.requires_no_invitation_code!
  u.confirmed_at = Time.current if u.respond_to?(:confirmed_at=)
  u.save!
  u
end

created_users = []
created_accounts = []
created_businesses = []

begin
  owner_a = create_test_user!('owner_a')
  admin_a = create_test_user!('admin_a')
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  invitee_ok = create_test_user!('invitee_ok', email: "Invitee.OK.#{SecureRandom.hex(4)}@example.test")
  wrong_user = create_test_user!('wrong_user')
  created_users.concat([owner_a, admin_a, member_a, owner_b, invitee_ok, wrong_user])

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Acme Group', slug: "acme-group-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Beta Group', slug: "beta-group-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: admin_a, role: 'admin', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  # 1. Provision general-key workspace by owner and admin + duplicate key rejection
  ws_a1 = nil
  r = run_check('WorkspaceProvisioner creates general-key workspaces for owner/admin with creator membership and rejects duplicates') do
    res1 = RevenueOS::WorkspaceProvisioner.create!(
      actor: owner_a,
      account: acct_a,
      name: 'Acme Logistics',
      key: 'acme-logistics'
    )
    ws_a1 = res1.business
    created_businesses << ws_a1

    res2 = RevenueOS::WorkspaceProvisioner.create!(
      actor: admin_a,
      account: acct_a,
      name: 'Acme Retail',
      key: 'acme_retail_01',
      category: 'retail'
    )
    created_businesses << res2.business

    dup_rejected = expect_error(ActiveRecord::RecordInvalid) do
      RevenueOS::WorkspaceProvisioner.create!(
        actor: owner_a,
        account: acct_a,
        name: 'Duplicate Key',
        key: 'acme-logistics'
      )
    end

    ws_a1.persisted? &&
      ws_a1.customer_account_id == acct_a.id &&
      res1.membership.user_id == owner_a.id &&
      res1.membership.role == 'owner' &&
      res2.business.persisted? &&
      res2.business.category == 'retail' &&
      res2.membership.user_id == admin_a.id &&
      dup_rejected
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. Backward compatibility for devforge/properties/client_* and invalid key / missing customer_account checks
  r = run_check('LeadIntelligence::Business preserves devforge/properties/client_* compatibility and validates customer_account') do
    devforge = LeadIntelligence::Business.find_by(key: 'devforge') ||
               LeadIntelligence::Business.new(key: 'devforge', name: 'DFS DevForge', category: 'software')
    properties = LeadIntelligence::Business.find_by(key: 'properties') ||
                 LeadIntelligence::Business.new(key: 'properties', name: 'Alexis Prime Properties', category: 'real_estate')
    client_biz = LeadIntelligence::Business.new(
      key: "client_#{SecureRandom.hex(8)}",
      name: 'Client Workspace',
      category: 'services',
      services: 'web design',
      search_keywords: 'website'
    )
    bad_upper = LeadIntelligence::Business.new(key: 'AcmeUpper', name: 'Bad', category: 'general')
    bad_hyphen = LeadIntelligence::Business.new(key: '-leading', name: 'Bad', category: 'general')
    missing_acct = LeadIntelligence::Business.new(
      key: 'valid-orphan-check',
      name: 'Missing Acct',
      category: 'general',
      customer_account_id: 999_999_999
    )

    devforge.valid? && properties.valid? && client_biz.valid? &&
      !bad_upper.valid? && !bad_hyphen.valid? && !missing_acct.valid?
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Negative authorization: member, revoked admin, suspended account, and cross-account user denied
  ws_b1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Ops', key: 'beta-ops').business
  created_businesses << ws_b1

  r = run_check('Negative authorization: member, cross-account user, and suspended account denied provisioning and invites') do
    member_prov_denied = expect_error(RevenueOS::WorkspaceProvisioner::AuthorizationError) do
      RevenueOS::WorkspaceProvisioner.create!(actor: member_a, account: acct_a, name: 'Unauthorized', key: 'unauth-member')
    end
    cross_prov_denied = expect_error(RevenueOS::WorkspaceProvisioner::AuthorizationError) do
      RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_a, name: 'Cross Tenant', key: 'unauth-cross')
    end
    member_inv_denied = expect_error(RevenueOS::InvitationService::AuthorizationError) do
      RevenueOS::InvitationService.invite!(actor: member_a, account: acct_a, email: 'someone@example.test')
    end
    cross_inv_denied = expect_error(RevenueOS::InvitationService::AuthorizationError) do
      RevenueOS::InvitationService.invite!(actor: owner_b, account: acct_a, email: 'someone@example.test')
    end

    acct_a.update!(status: 'suspended')
    suspended_prov_denied = expect_error(RevenueOS::WorkspaceProvisioner::AuthorizationError) do
      RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Suspended', key: 'unauth-susp')
    end
    acct_a.update!(status: 'active')

    member_prov_denied && cross_prov_denied && member_inv_denied && cross_inv_denied && suspended_prov_denied
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Cross-account invitation binding & DB check constraints (no direct owner invite)
  r = run_check('Cross-account invitation binding and owner account_role are rejected by model and PostgreSQL') do
    cross_bind = RevenueOS::WorkspaceInvitation.new(
      customer_account: acct_a,
      business: ws_b1,
      invited_by_user: owner_a,
      email: 'cross@example.test',
      account_role: 'member',
      workspace_role: 'member',
      token_digest: Digest::SHA256.hexdigest('cross-bind-test'),
      status: 'pending',
      expires_at: 1.day.from_now
    )
    cross_bind_invalid = !cross_bind.valid? && cross_bind.errors[:business].any?

    owner_role_invalid = expect_error(ActiveRecord::RecordInvalid) do
      RevenueOS::InvitationService.invite!(actor: owner_a, account: acct_a, email: 'noowner@example.test', account_role: 'owner')
    end

    ws_role_without_biz = RevenueOS::WorkspaceInvitation.new(
      customer_account: acct_a,
      business: nil,
      invited_by_user: owner_a,
      email: 'nobiz@example.test',
      account_role: 'member',
      workspace_role: 'admin',
      token_digest: Digest::SHA256.hexdigest('no-biz-test'),
      status: 'pending',
      expires_at: 1.day.from_now
    )
    ws_role_invalid = !ws_role_without_biz.valid?

    conn = ActiveRecord::Base.connection
    owner_pg_blocked = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO workspace_invitations
          (customer_account_id, invited_by_user_id, email, account_role, token_digest, status, expires_at, created_at, updated_at)
        VALUES
          (#{acct_a.id}, #{owner_a.id}, 'pgowner@example.test', 'owner', '#{Digest::SHA256.hexdigest('pg-owner-test')}', 'pending', NOW() + INTERVAL '1 day', NOW(), NOW())
      SQL
    end

    cross_bind_invalid && owner_role_invalid && ws_role_invalid && owner_pg_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 5. Token hygiene, wrong-email denial, valid acceptance, TenantContext verification, and replay protection
  r = run_check('Token hygiene, case-insensitive accept, membership creation, wrong-email fail-closed, and replay block') do
    issued = RevenueOS::InvitationService.invite!(
      actor: owner_a,
      account: acct_a,
      email: "  #{invitee_ok.email.upcase}  ",
      account_role: 'admin',
      business: ws_a1,
      workspace_role: 'admin',
      ttl: 3.days
    )
    inv = issued[:invitation]
    raw_token = issued[:raw_token]

    # Raw token must never be stored in DB; only SHA-256 hex digest is persisted
    token_hashed = inv.token_digest == Digest::SHA256.hexdigest(raw_token) &&
                   inv.token_digest != raw_token &&
                   !inv.attributes.values.map(&:to_s).include?(raw_token)
    email_normalized = inv.email == invitee_ok.email.downcase

    # Wrong-email user fails closed and keeps invitation pending
    wrong_email_denied = expect_error(RevenueOS::InvitationService::AuthorizationError) do
      RevenueOS::InvitationService.accept!(raw_token: raw_token, user: wrong_user)
    end
    still_pending = inv.reload.status == 'pending'

    # Matching-email user succeeds atomically
    accepted = RevenueOS::InvitationService.accept!(raw_token: raw_token, user: invitee_ok)
    inv.reload

    # TenantContext now resolves for invitee_ok on acct_a + ws_a1
    ctx = RevenueOS::TenantContext.resolve(user: invitee_ok, account: acct_a, business: ws_a1)

    # Replaying the same token fails closed
    replay_blocked = expect_error(RevenueOS::InvitationService::InvalidTokenError) do
      RevenueOS::InvitationService.accept!(raw_token: raw_token, user: invitee_ok)
    end

    token_hashed && email_normalized && wrong_email_denied && still_pending &&
      inv.status == 'accepted' && inv.accepted_by_user_id == invitee_ok.id && inv.accepted_at.present? &&
      accepted.account_membership.role == 'admin' && accepted.account_membership.active? &&
      accepted.business_membership.role == 'admin' &&
      ctx.present? && ctx.business.id == ws_a1.id &&
      replay_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 6. Expired and revoked invitations fail closed; unauthorized revoke denied
  r = run_check('Expired and revoked invitations fail closed; unauthorized revoke is denied') do
    exp_issued = RevenueOS::InvitationService.invite!(
      actor: admin_a,
      account: acct_a,
      email: wrong_user.email,
      account_role: 'member',
      ttl: 1.hour
    )
    exp_issued[:invitation].update_column(:expires_at, 1.minute.ago)
    expired_blocked = expect_error(RevenueOS::InvitationService::InvalidTokenError) do
      RevenueOS::InvitationService.accept!(raw_token: exp_issued[:raw_token], user: wrong_user)
    end

    rev_issued = RevenueOS::InvitationService.invite!(
      actor: owner_a,
      account: acct_a,
      email: wrong_user.email,
      account_role: 'member',
      ttl: 2.days
    )
    member_revoke_denied = expect_error(RevenueOS::InvitationService::AuthorizationError) do
      RevenueOS::InvitationService.revoke!(actor: member_a, invitation: rev_issued[:invitation])
    end
    cross_revoke_denied = expect_error(RevenueOS::InvitationService::AuthorizationError) do
      RevenueOS::InvitationService.revoke!(actor: owner_b, invitation: rev_issued[:invitation])
    end

    revoked = RevenueOS::InvitationService.revoke!(actor: admin_a, invitation: rev_issued[:invitation])
    revoked_accept_blocked = expect_error(RevenueOS::InvitationService::InvalidTokenError) do
      RevenueOS::InvitationService.accept!(raw_token: rev_issued[:raw_token], user: wrong_user)
    end

    expired_blocked && member_revoke_denied && cross_revoke_denied &&
      revoked.status == 'revoked' && revoked_accept_blocked
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
exit(failed == 0 ? 0 : 1)
