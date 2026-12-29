# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 2.1:
# CustomerAccount -> BusinessWorkspace -> Membership hierarchy,
# DB constraints, idempotent backfill, and negative cross-tenant isolation.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'securerandom'

passed = 0
failed = 0

def assert_true(label, condition, detail = nil)
  if condition
    puts "PASS: #{label}"
    true
  else
    puts "FAIL: #{label}#{detail ? " — #{detail}" : ''}"
    false
  end
end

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

def create_test_user!(tag)
  u = User.new(
    email: "s21_#{tag}_#{SecureRandom.hex(4)}@example.test",
    username: "s21_#{tag}_#{SecureRandom.hex(4)}",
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
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  created_users.concat([owner_a, member_a, owner_b])

  # 1. CustomerAccount model validations
  r = run_check('CustomerAccount validates name, slug format, and status') do
    bad_slug = RevenueOS::CustomerAccount.new(name: 'Bad', slug: 'Upper_Case!', owner: owner_a, status: 'active')
    bad_status = RevenueOS::CustomerAccount.new(name: 'Bad', slug: 'valid-slug-1', owner: owner_a, status: 'bogus')
    missing_name = RevenueOS::CustomerAccount.new(name: '', slug: 'valid-slug-2', owner: owner_a, status: 'active')
    !bad_slug.valid? && !bad_status.valid? && !missing_name.valid?
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. CustomerAccount DB check constraints & unique slug index
  r = run_check('CustomerAccount DB check constraints and unique slug index enforce integrity') do
    acct = RevenueOS::CustomerAccount.create!(name: 'Constraint Test', slug: 'constraint-test-acct', owner: owner_a, status: 'active')
    created_accounts << acct

    dup_model_blocked = !RevenueOS::CustomerAccount.new(name: 'Dup', slug: 'constraint-test-acct', owner: owner_a, status: 'active').valid?

    conn = ActiveRecord::Base.connection
    bad_status_pg = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO customer_accounts (slug, name, status, owner_user_id, created_at, updated_at)
        VALUES ('pg-bad-status', 'PG Bad', 'invalid_status', #{owner_a.id}, NOW(), NOW())
      SQL
    end

    bad_slug_pg = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO customer_accounts (slug, name, status, owner_user_id, created_at, updated_at)
        VALUES ('INVALID_SLUG', 'PG Bad Slug', 'active', #{owner_a.id}, NOW(), NOW())
      SQL
    end

    dup_slug_pg = expect_error(ActiveRecord::RecordNotUnique) do
      conn.execute(<<~SQL)
        INSERT INTO customer_accounts (slug, name, status, owner_user_id, created_at, updated_at)
        VALUES ('constraint-test-acct', 'PG Dup', 'active', #{owner_a.id}, NOW(), NOW())
      SQL
    end

    dup_model_blocked && bad_status_pg && bad_slug_pg && dup_slug_pg
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. AccountMembership validations, DB check constraints & unique (customer_account_id, user_id)
  r = run_check('AccountMembership validations, DB check constraints, and uniqueness enforce integrity') do
    acct = created_accounts.first
    m = RevenueOS::AccountMembership.create!(customer_account: acct, user: owner_a, role: 'owner', status: 'active')
    dup_model = !RevenueOS::AccountMembership.new(customer_account: acct, user: owner_a, role: 'admin', status: 'active').valid?
    bad_role = !RevenueOS::AccountMembership.new(customer_account: acct, user: member_a, role: 'superadmin', status: 'active').valid?
    bad_status = !RevenueOS::AccountMembership.new(customer_account: acct, user: member_a, role: 'member', status: 'deleted').valid?

    conn = ActiveRecord::Base.connection
    bad_role_pg = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO account_memberships (customer_account_id, user_id, role, status, created_at, updated_at)
        VALUES (#{acct.id}, #{member_a.id}, 'godmode', 'active', NOW(), NOW())
      SQL
    end

    bad_status_pg = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO account_memberships (customer_account_id, user_id, role, status, created_at, updated_at)
        VALUES (#{acct.id}, #{member_a.id}, 'member', 'ghost', NOW(), NOW())
      SQL
    end

    dup_pair_pg = expect_error(ActiveRecord::RecordNotUnique) do
      conn.execute(<<~SQL)
        INSERT INTO account_memberships (customer_account_id, user_id, role, status, created_at, updated_at)
        VALUES (#{acct.id}, #{owner_a.id}, 'member', 'active', NOW(), NOW())
      SQL
    end

    m.persisted? && dup_model && bad_role && bad_status && bad_role_pg && bad_status_pg && dup_pair_pg
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Idempotent AccountBackfill attaching devforge & properties without hardcoding pilot names into schema/models
  devforge = LeadIntelligence::Business.find_by(key: 'devforge') || LeadIntelligence::Business.create!(
    key: 'devforge', name: 'DFS DevForge', category: 'software'
  )
  properties = LeadIntelligence::Business.find_by(key: 'properties') || LeadIntelligence::Business.create!(
    key: 'properties', name: 'Alexis Prime Properties', category: 'real_estate'
  )
  devforge.update!(customer_account: nil)
  properties.update!(customer_account: nil)

  LeadIntelligence::Membership.find_or_create_by!(user: owner_a, business: devforge) { |m| m.role = 'owner' }
  LeadIntelligence::Membership.find_or_create_by!(user: member_a, business: devforge) { |m| m.role = 'member' }
  LeadIntelligence::Membership.find_or_create_by!(user: owner_a, business: properties) { |m| m.role = 'owner' }

  r = run_check('AccountBackfill attaches devforge & properties idempotently with zero duplicates') do
    res1 = RevenueOS::AccountBackfill.attach_orphans!(
      owner: owner_a,
      account_slug: 'pilot-owner-account',
      account_name: 'Pilot Owner Account',
      business_keys: %w[devforge properties]
    )
    created_accounts << res1.account

    count_accounts_after_1 = RevenueOS::CustomerAccount.where(slug: 'pilot-owner-account').count
    count_memberships_after_1 = RevenueOS::AccountMembership.where(customer_account: res1.account).count

    res2 = RevenueOS::AccountBackfill.attach_orphans!(
      owner: owner_a,
      account_slug: 'pilot-owner-account',
      account_name: 'Pilot Owner Account',
      business_keys: %w[devforge properties]
    )

    count_accounts_after_2 = RevenueOS::CustomerAccount.where(slug: 'pilot-owner-account').count
    count_memberships_after_2 = RevenueOS::AccountMembership.where(customer_account: res1.account).count

    wrong_owner_blocked = expect_error(ArgumentError) do
      RevenueOS::AccountBackfill.attach_orphans!(
        owner: owner_b,
        account_slug: 'pilot-owner-account',
        account_name: 'Hijack Attempt'
      )
    end

    res1.attached_business_ids.sort == [devforge.id, properties.id].sort &&
      res2.attached_business_ids.empty? &&
      res2.created_membership_user_ids.empty? &&
      count_accounts_after_1 == 1 && count_accounts_after_2 == 1 &&
      count_memberships_after_1 == 2 && count_memberships_after_2 == 2 &&
      devforge.reload.customer_account_id == res1.account.id &&
      properties.reload.customer_account_id == res1.account.id &&
      wrong_owner_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 5. Positive TenantContext.resolve + Current scoping
  acct_a = RevenueOS::CustomerAccount.find_by!(slug: 'pilot-owner-account')
  r = run_check('TenantContext.resolve succeeds for authorized member and scopes RevenueOS::Current') do
    ctx = RevenueOS::TenantContext.resolve(user: member_a, account_slug: 'pilot-owner-account', business_key: 'devforge')
    inside_match = false
    RevenueOS::TenantContext.with_context!(user: member_a, account_slug: 'pilot-owner-account', business_key: 'devforge') do |scoped|
      inside_match = (RevenueOS::Current.user == member_a &&
        RevenueOS::Current.account == acct_a &&
        RevenueOS::Current.business == devforge &&
        scoped.account_membership.role == 'member' &&
        scoped.business_membership.role == 'member')
    end
    reset_after = RevenueOS::Current.user.nil? && RevenueOS::Current.account.nil? && RevenueOS::Current.business.nil?
    ctx.present? && inside_match && reset_after
  end
  r == 1 ? passed += 1 : failed += 1

  # 6. Negative cross-tenant isolation tests (Account A vs Account B)
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Tenant B Corp', slug: 'tenant-b-corp', owner: owner_b, status: 'active')
  created_accounts << acct_b
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  biz_b = LeadIntelligence::Business.create!(
    key: "client_#{SecureRandom.hex(8)}",
    name: 'Tenant B Workspace',
    category: 'consulting',
    services: 'advisory',
    search_keywords: 'consulting',
    customer_account: acct_b
  )
  created_businesses << biz_b
  LeadIntelligence::Membership.create!(user: owner_b, business: biz_b, role: 'owner')

  r = run_check('Cross-tenant isolation: User A in Account A cannot resolve Business B in Account B') do
    via_acct_a = RevenueOS::TenantContext.resolve(user: owner_a, account: acct_a, business: biz_b)
    via_acct_b = RevenueOS::TenantContext.resolve(user: owner_a, account: acct_b, business: biz_b)
    via_biz_only = RevenueOS::TenantContext.resolve(user: owner_a, business_key: biz_b.key)
    with_ctx_raises = expect_error(RevenueOS::TenantContext::UnauthorizedError) do
      RevenueOS::TenantContext.with_context!(user: owner_a, account: acct_a, business: biz_b) { :unreachable }
    end

    # Even if a stale business membership exists on biz_b, cross-account mismatch MUST fail closed
    stale_bm = LeadIntelligence::Membership.create!(user: owner_a, business: biz_b, role: 'member')
    via_acct_a_with_stale_bm = RevenueOS::TenantContext.resolve(user: owner_a, account: acct_a, business: biz_b)
    stale_bm.destroy!

    via_acct_a.nil? && via_acct_b.nil? && via_biz_only.nil? && with_ctx_raises && via_acct_a_with_stale_bm.nil?
  end
  r == 1 ? passed += 1 : failed += 1

  # 7. Revoked/invited account membership, suspended account, deactivated user, and orphaned business fail closed
  r = run_check('Fail-closed checks: revoked/invited membership, suspended account, deactivated user, orphaned business') do
    am = RevenueOS::AccountMembership.find_by!(customer_account: acct_a, user: member_a)

    am.update!(status: 'revoked')
    revoked_res = RevenueOS::TenantContext.resolve(user: member_a, account: acct_a, business: devforge)

    am.update!(status: 'invited')
    invited_res = RevenueOS::TenantContext.resolve(user: member_a, account: acct_a, business: devforge)

    am.update!(status: 'active')
    acct_a.update!(status: 'suspended')
    suspended_res = RevenueOS::TenantContext.resolve(user: member_a, account: acct_a, business: devforge)
    acct_a.update!(status: 'active')

    member_a.update_column(:deactivated_at, Time.current)
    deactivated_res = RevenueOS::TenantContext.resolve(user: member_a, account: acct_a, business: devforge)
    member_a.update_column(:deactivated_at, nil)

    orphan_biz = LeadIntelligence::Business.create!(
      key: "client_#{SecureRandom.hex(8)}",
      name: 'Orphan Workspace',
      category: 'consulting',
      services: 'advisory',
      search_keywords: 'consulting',
      customer_account: nil
    )
    created_businesses << orphan_biz
    LeadIntelligence::Membership.create!(user: owner_a, business: orphan_biz, role: 'owner')
    orphan_res = RevenueOS::TenantContext.resolve(user: owner_a, business: orphan_biz)

    revoked_res.nil? && invited_res.nil? && suspended_res.nil? && deactivated_res.nil? && orphan_res.nil?
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  created_businesses.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Business.where(key: %w[devforge properties]).update_all(customer_account_id: nil)
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_users.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
exit(failed == 0 ? 0 : 1)
