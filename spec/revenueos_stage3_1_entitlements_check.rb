# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 3.1:
# Feature Registry, SubscriptionPlan, immutable PlanVersion, AccountSubscription,
# EntitlementGuard, and WorkspaceProvisioner limit enforcement.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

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

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s31_#{tag}_#{suffix}@example.test",
    username: "s31_#{tag}_#{suffix}",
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
created_plan_versions = []
created_plans = []
created_features = []

begin
  owner_a = create_test_user!('owner_a')
  owner_b = create_test_user!('owner_b')
  created_users.concat([owner_a, owner_b])

  # 1. Feature Registry & rejecting unregistered/inactive features on PlanVersion
  f_crm = RevenueOS::Feature.create!(key: 'crm_core', name: 'Core CRM', category: 'sales', active: true)
  f_ai = RevenueOS::Feature.create!(key: 'ai_assistant', name: 'AI Assistant', category: 'ai', active: true)
  f_inactive = RevenueOS::Feature.create!(key: 'legacy_beta', name: 'Legacy Beta', category: 'labs', active: false)
  created_features.concat([f_crm, f_ai, f_inactive])

  basic_plan = RevenueOS::SubscriptionPlan.create!(code: 'basic', name: 'Basic')
  plus_plan = RevenueOS::SubscriptionPlan.create!(code: 'plus', name: 'Plus')
  ent_plan = RevenueOS::SubscriptionPlan.create!(code: 'enterprise', name: 'Enterprise')
  created_plans.concat([basic_plan, plus_plan, ent_plan])

  r = run_check('Feature Registry rejects unregistered or inactive features on PlanVersion') do
    unregistered_pv = RevenueOS::PlanVersion.new(
      subscription_plan: basic_plan,
      version_number: 1,
      currency: 'NGN',
      monthly_price_minor: 3_500_000,
      business_limit: 1,
      feature_keys: %w[crm_core nonexistent_feature]
    )
    inactive_pv = RevenueOS::PlanVersion.new(
      subscription_plan: basic_plan,
      version_number: 1,
      currency: 'NGN',
      monthly_price_minor: 3_500_000,
      business_limit: 1,
      feature_keys: %w[crm_core legacy_beta]
    )
    !unregistered_pv.valid? && unregistered_pv.errors[:feature_keys].any? &&
      !inactive_pv.valid? && inactive_pv.errors[:feature_keys].any?
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. Immutability of published PlanVersion
  basic_v1 = RevenueOS::PlanVersion.create!(
    subscription_plan: basic_plan,
    version_number: 1,
    currency: 'NGN',
    monthly_price_minor: 3_500_000,
    annual_price_minor: 35_700_000,
    business_limit: 1,
    human_limit: 1,
    ai_credits_monthly: 5_000,
    discovery_monthly: 150,
    storage_mb: 500,
    feature_keys: %w[crm_core],
    published: false
  )
  created_plan_versions << basic_v1

  r = run_check('PlanVersion allows draft edits before publish and blocks mutations once published') do
    # Draft edit allowed
    basic_v1.update!(storage_mb: 512)
    # Publish
    basic_v1.update!(published: true)

    price_blocked = !basic_v1.update(monthly_price_minor: 4_000_000)
    basic_v1.reload
    limit_blocked = !basic_v1.update(business_limit: 5)
    basic_v1.reload
    feature_blocked = !basic_v1.update(feature_keys: %w[crm_core ai_assistant])
    basic_v1.reload
    unpublish_blocked = !basic_v1.update(published: false)
    basic_v1.reload

    price_blocked && limit_blocked && feature_blocked && unpublish_blocked &&
      basic_v1.published? && basic_v1.monthly_price_minor == 3_500_000 && basic_v1.business_limit == 1
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Basic plan (business_limit: 1) allows 1st workspace and blocks 2nd workspace
  acct_a = RevenueOS::CustomerAccount.create!(name: 'Basic Tenant A', slug: "s31-a-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Basic Tenant B', slug: "s31-b-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  sub_a = RevenueOS::AccountSubscription.create!(
    customer_account: acct_a,
    plan_version: basic_v1,
    status: 'active',
    billing_cycle: 'monthly',
    starts_at: 1.day.ago,
    ends_at: 29.days.from_now
  )
  sub_b = RevenueOS::AccountSubscription.create!(
    customer_account: acct_b,
    plan_version: basic_v1,
    status: 'active',
    billing_cycle: 'monthly',
    starts_at: 1.day.ago,
    ends_at: 29.days.from_now
  )

  r = run_check('Basic plan (business_limit: 1) allows 1 workspace and blocks 2nd workspace via EntitlementGuard') do
    guard_before = RevenueOS::EntitlementGuard.new(acct_a)
    rem_before = guard_before.remaining_workspaces
    crm_on = guard_before.feature_enabled?('crm_core')
    ai_off = !guard_before.feature_enabled?('ai_assistant')

    ws1 = RevenueOS::WorkspaceProvisioner.create!(
      actor: owner_a, account: acct_a, name: 'Workspace One', key: "s31-ws1-#{SecureRandom.hex(3)}"
    ).business
    created_businesses << ws1

    guard_after = RevenueOS::EntitlementGuard.new(acct_a)
    rem_after = guard_after.remaining_workspaces
    second_blocked = expect_error(RevenueOS::EntitlementGuard::LimitExceededError) do
      RevenueOS::WorkspaceProvisioner.create!(
        actor: owner_a, account: acct_a, name: 'Workspace Two', key: "s31-ws2-#{SecureRandom.hex(3)}"
      )
    end

    rem_before == 1 && crm_on && ai_off && ws1.persisted? && rem_after == 0 && second_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Upgrade to Plus (business_limit: 3) + version pinning + Enterprise unlimited
  plus_v1 = RevenueOS::PlanVersion.create!(
    subscription_plan: plus_plan,
    version_number: 1,
    currency: 'NGN',
    monthly_price_minor: 8_500_000,
    annual_price_minor: 86_700_000,
    business_limit: 3,
    human_limit: 3,
    ai_credits_monthly: 15_000,
    discovery_monthly: 500,
    storage_mb: 2_048,
    feature_keys: %w[crm_core ai_assistant],
    published: true
  )
  basic_v2 = RevenueOS::PlanVersion.create!(
    subscription_plan: basic_plan,
    version_number: 2,
    currency: 'NGN',
    monthly_price_minor: 4_000_000,
    business_limit: 2,
    feature_keys: %w[crm_core],
    published: true
  )
  ent_v1 = RevenueOS::PlanVersion.create!(
    subscription_plan: ent_plan,
    version_number: 1,
    currency: 'NGN',
    monthly_price_minor: 75_000_000,
    business_limit: nil,
    feature_keys: %w[crm_core ai_assistant],
    published: true
  )
  created_plan_versions.concat([plus_v1, basic_v2, ent_v1])

  r = run_check('Upgrading Account A to Plus unlocks workspaces & features while Account B stays pinned to Basic v1') do
    RevenueOS::AccountSubscription.create!(
      customer_account: acct_a,
      plan_version: plus_v1,
      status: 'active',
      billing_cycle: 'monthly',
      starts_at: Time.current,
      ends_at: 30.days.from_now
    )

    ws2 = RevenueOS::WorkspaceProvisioner.create!(
      actor: owner_a, account: acct_a, name: 'Workspace Two', key: "s31-ws2-#{SecureRandom.hex(3)}"
    ).business
    created_businesses << ws2

    guard_a = RevenueOS::EntitlementGuard.new(acct_a)
    guard_b = RevenueOS::EntitlementGuard.new(acct_b)

    # Enterprise unlimited check
    sub_b.update!(plan_version: ent_v1)
    guard_ent = RevenueOS::EntitlementGuard.new(acct_b)
    ent_unlimited = guard_ent.can_create_workspace? && guard_ent.remaining_workspaces.nil?
    sub_b.update!(plan_version: basic_v1)

    ws2.persisted? &&
      guard_a.feature_enabled?('ai_assistant') &&
      guard_a.remaining_workspaces == 1 &&
      guard_b.subscription.plan_version_id == basic_v1.id &&
      guard_b.remaining_workspaces == 1 &&
      ent_unlimited
  end
  r == 1 ? passed += 1 : failed += 1

  # 5. Fail-closed checks: expired, suspended, pending subscriptions + suspended account + deactivated feature
  r = run_check('Fail-closed: expired/suspended/pending subscriptions, suspended account, and inactive feature deny access') do
    sub_current = acct_a.current_subscription

    results = %w[expired suspended pending].map do |bad_status|
      sub_current.update!(status: bad_status)
      g = RevenueOS::EntitlementGuard.new(acct_a)
      feat_denied = !g.feature_enabled?('crm_core')
      ws_denied = !g.can_create_workspace?
      prov_denied = expect_error(RevenueOS::EntitlementGuard::SubscriptionInactiveError) do
        RevenueOS::WorkspaceProvisioner.create!(
          actor: owner_a, account: acct_a, name: 'Blocked', key: "s31-blk-#{SecureRandom.hex(3)}"
        )
      end
      feat_denied && ws_denied && prov_denied
    end

    sub_current.update!(status: 'active')
    acct_a.update!(status: 'suspended')
    g_susp = RevenueOS::EntitlementGuard.new(acct_a)
    susp_acct_denied = !g_susp.entitled? && !g_susp.feature_enabled?('crm_core') && !g_susp.can_create_workspace?
    acct_a.update!(status: 'active')

    f_ai.update!(active: false)
    inactive_feat_denied = !RevenueOS::EntitlementGuard.new(acct_a).feature_enabled?('ai_assistant')
    f_ai.update!(active: true)

    results.all? && susp_acct_denied && inactive_feat_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_plan_versions.uniq.each { |pv| pv.destroy if pv&.persisted? }
  created_plans.uniq.each { |p| p.destroy if p&.persisted? }
  created_features.uniq.each { |f| f.destroy if f&.persisted? }
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 3.1 verification failed (#{failed} failed)" if failed > 0
