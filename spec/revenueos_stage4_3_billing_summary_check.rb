# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 4.3:
# Read-only GET /api/v1/revenue_os/accounts/:account_slug/billing_summary endpoint.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

PASSWORD = 'StrongTestPassword!2026'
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

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s43_#{tag}_#{suffix}@example.test",
    username: "s43_#{tag}_#{suffix}",
    password: PASSWORD,
    password_confirmation: PASSWORD
  )
  u.requires_no_invitation_code!
  u.confirmed_at = Time.current if u.respond_to?(:confirmed_at=)
  u.save!
  u
end

def extract_csrf(body)
  if (m = body.match(/name="csrf-token"\s+content="([^"]+)"/))
    m[1]
  elsif (m = body.match(/name="authenticity_token"\s+value="([^"]+)"/))
    m[1]
  end
end

def sign_in_session(user)
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.host! 'localhost'
  sess.get '/users/sign_in'
  csrf = extract_csrf(sess.response.body)
  raise 'Failed to extract login CSRF token' unless csrf

  sess.post '/users/sign_in', params: {
    user: { login: user.email, password: PASSWORD },
    authenticity_token: csrf
  }
  raise "Expected sign_in redirect, got #{sess.response.status}" unless [302, 303].include?(sess.response.status)

  sess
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Summary Alpha', slug: "s43-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Summary Beta', slug: "s43-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  feat = RevenueOS::Feature.find_by(key: 'crm_core')
  unless feat
    feat = RevenueOS::Feature.create!(key: 'crm_core', name: 'Core CRM', category: 'sales', active: true)
    created_features << feat
  end

  plan = RevenueOS::SubscriptionPlan.create!(code: "plus_#{SecureRandom.hex(3)}", name: 'Plus')
  created_plans << plan

  pv = RevenueOS::PlanVersion.create!(
    subscription_plan: plan,
    version_number: 1,
    currency: 'NGN',
    monthly_price_minor: 8_500_000,
    business_limit: 3,
    feature_keys: %w[crm_core],
    published: true
  )
  created_plan_versions << pv

  RevenueOS::AccountSubscription.create!(
    customer_account: acct_a,
    plan_version: pv,
    status: 'active',
    billing_cycle: 'monthly',
    starts_at: 1.day.ago,
    ends_at: 29.days.from_now
  )

  ws = RevenueOS::WorkspaceProvisioner.create!(
    actor: owner_a, account: acct_a, name: 'Alpha Main', key: "s43-ws-#{SecureRandom.hex(3)}"
  ).business
  created_businesses << ws

  RevenueOS::Finance::Ledger.post!(
    account: acct_a,
    entry_type: 'credit_grant',
    amount_minor: 250_000,
    idempotency_key: "s43-grant-#{SecureRandom.hex(4)}"
  )

  RevenueOS::Finance::BudgetAllocation.create!(
    customer_account: acct_a,
    business: ws,
    name: 'Marketing F2 Budget',
    currency: 'NGN',
    limit_minor: 500_000
  )

  # 1. Unauthenticated request returns 401 JSON + Cache-Control: no-store
  r = run_check('Unauthenticated billing_summary returns 401 JSON with Cache-Control: no-store') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/billing_summary"
    anon.response.status == 401 &&
      anon.response.media_type == 'application/json' &&
      anon.response.headers['Cache-Control'].to_s.include?('no-store')
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. Authorized account member receives exact 200 JSON matching plan, credits, and F2 budget
  sess_a = sign_in_session(owner_a)
  r = run_check('Authorized member receives exact 200 JSON for plan, workspaces, credits, and F2 budget') do
    sess_a.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/billing_summary",
      headers: { 'Accept' => 'application/json' }
    body = JSON.parse(sess_a.response.body)

    sess_a.response.status == 200 &&
      sess_a.response.headers['Cache-Control'].to_s.include?('no-store') &&
      body.dig('account', 'slug') == acct_a.slug &&
      body.dig('subscription', 'plan_name') == 'Plus' &&
      body.dig('subscription', 'version_number') == 1 &&
      body.dig('subscription', 'entitled') == true &&
      body.dig('subscription', 'business_limit') == 3 &&
      body.dig('subscription', 'workspaces_used') == 1 &&
      body.dig('subscription', 'remaining_workspaces') == 2 &&
      body.dig('credits', 'currency') == 'NGN' &&
      body.dig('credits', 'balance_minor') == 250_000 &&
      body['budgets'].size == 1 &&
      body.dig('budgets', 0, 'financial_autonomy_level') == 'F2' &&
      body.dig('budgets', 0, 'available_minor') == 500_000
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Cross-tenant user (Account B) is denied Account A's billing_summary (403)
  sess_b = sign_in_session(owner_b)
  r = run_check('Cross-tenant user (Account B) is denied Account A billing_summary (403)') do
    sess_b.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/billing_summary",
      headers: { 'Accept' => 'application/json' }
    sess_b.response.status == 403
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::Finance::BudgetReservation.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Finance::BudgetAllocation.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Finance::LedgerEntry.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_plan_versions.uniq.each { |p| p.destroy if p&.persisted? }
  created_plans.uniq.each { |p| p.destroy if p&.persisted? }
  created_features.uniq.each { |f| f.destroy if f&.persisted? }
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 4.3 verification failed (#{failed} failed)" if failed > 0
