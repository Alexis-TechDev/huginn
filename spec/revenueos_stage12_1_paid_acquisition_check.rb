# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R5 Stage 12.1:
# Paid Acquisition Accounts, SpendingGuard-Enforced Ad Campaigns & Spend Reconciliation.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

puts '=== DFS RevenueOS R5 Stage 12.1: Paid Acquisition & SpendingGuard Verification ==='

PASSWORD = 'StrongTestPassword!2026'
passed = 0
failed = 0

def assert_eq(label, actual, expected)
  if actual == expected
    puts "  [PASS] #{label}"
    true
  else
    puts "  [FAIL] #{label}: expected=#{expected.inspect}, actual=#{actual.inspect}"
    false
  end
end

def assert_true(label, cond)
  if cond
    puts "  [PASS] #{label}"
    true
  else
    puts "  [FAIL] #{label}"
    false
  end
end

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s121_#{tag}_#{suffix}@example.test",
    username: "s121_#{tag}_#{suffix}",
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

  sess.get '/workspace'
  post_csrf = extract_csrf(sess.response.body)
  raise 'Failed to extract authenticated CSRF token' unless post_csrf

  [sess, post_csrf]
end

def json_headers(csrf = nil)
  h = { 'CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json' }
  h['X-CSRF-Token'] = csrf if csrf
  h
end

# 1. Setup synthetic accounts, users, workspaces, and F2 budget allocations
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')

suffix = SecureRandom.hex(3)
account_a = RevenueOS::CustomerAccount.create!(slug: "s121-acct-a-#{suffix}", name: 'Stage 12 Account A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s121-acct-b-#{suffix}", name: 'Stage 12 Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

biz_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s121-ws-a-#{suffix}", name: 'Stage 12 Workspace A').business
LeadIntelligence::Membership.create!(user: member_a, business: biz_a, role: 'member')
biz_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: account_b, key: "s121-ws-b-#{suffix}", name: 'Stage 12 Workspace B').business

# Fund Account A credits & create F2 BudgetAllocation (NGN 500,000.00 = 50_000_000 kobo)
RevenueOS::Finance::Ledger.post!(
  account: account_a,
  business: biz_a,
  entry_type: 'credit_grant',
  amount_minor: 50_000_000,
  currency: 'NGN',
  idempotency_key: "s121-grant-a-#{suffix}"
)

budget_a = RevenueOS::Finance::BudgetAllocation.create!(
  customer_account: account_a,
  business: biz_a,
  name: 'Q4 Paid Acquisition F2 Budget',
  currency: 'NGN',
  limit_minor: 50_000_000,
  financial_autonomy_level: 'F2',
  approval_version: 1,
  status: 'active'
)

budget_b = RevenueOS::Finance::BudgetAllocation.create!(
  customer_account: account_b,
  business: biz_b,
  name: 'Account B Budget',
  currency: 'NGN',
  limit_minor: 20_000_000,
  financial_autonomy_level: 'F2',
  approval_version: 1,
  status: 'active'
)

# 2. Model & PG Constraint checks
puts "\n--- 1. Model & PG Constraint Checks ---"
bad_platform = RevenueOS::Ads::AdAccount.new(
  customer_account: account_a, business: biz_a, platform: 'snapchat',
  external_account_id: 'act_001', account_name: 'Bad Platform'
)
(assert_eq('Reject invalid ad platform', bad_platform.valid?, false) ? passed += 1 : failed += 1)

valid_ad_acc = RevenueOS::Ads::AdAccount.create!(
  customer_account: account_a, business: biz_a, platform: 'meta',
  external_account_id: "act_meta_#{suffix}", account_name: 'Account A Meta Ads'
)

bad_daily_cap = RevenueOS::Ads::AdCampaign.new(
  customer_account: account_a, business: biz_a, ad_account: valid_ad_acc,
  budget_allocation: budget_a, created_by_user: owner_a,
  name: 'Bad Cap Campaign', objective: 'leads', currency: 'NGN',
  total_budget_minor: 10_000_000, daily_cap_minor: 12_000_000
)
(assert_eq('Reject daily_cap_minor > total_budget_minor', bad_daily_cap.valid?, false) ? passed += 1 : failed += 1)

cross_budget_campaign = RevenueOS::Ads::AdCampaign.new(
  customer_account: account_a, business: biz_a, ad_account: valid_ad_acc,
  budget_allocation: budget_b, created_by_user: owner_a,
  name: 'Cross Account Budget', objective: 'leads', currency: 'NGN',
  total_budget_minor: 5_000_000, daily_cap_minor: 1_000_000
)
(assert_eq('Reject cross-account budget_allocation on AdCampaign', cross_budget_campaign.valid?, false) ? passed += 1 : failed += 1)

# 3. Negative Auth & Unauthenticated Check
puts "\n--- 2. Unauthenticated & Role/Cross-Tenant Auth Checks ---"
base_a = "/api/v1/revenue_os/accounts/#{account_a.slug}/workspaces/#{biz_a.key}"

anon = ActionDispatch::Integration::Session.new(Rails.application)
anon.host! 'localhost'
anon.get "#{base_a}/ad_accounts", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /ad_accounts returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('Unauthenticated response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)

member_sess, member_csrf = sign_in_session(member_a)
member_sess.post "#{base_a}/ad_accounts",
                 params: { platform: 'google', external_account_id: "gads_deny_#{suffix}", account_name: 'Member Attempt' }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /ad_accounts denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# 4. Owner creates AdAccount and Draft AdCampaign via API
puts "\n--- 3. AdAccount & AdCampaign API + SpendingGuard Launch Checks ---"
owner_a_sess, owner_a_csrf = sign_in_session(owner_a)

owner_a_sess.post "#{base_a}/ad_accounts",
                  params: { platform: 'google', external_account_id: "gads_2002_#{suffix}", account_name: 'Account A Google Ads' }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /ad_accounts returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
google_acc_id = JSON.parse(owner_a_sess.response.body).dig('ad_account', 'id')
(assert_true('AuditEvent ads.account_connected recorded', RevenueOS::AuditEvent.where(action: 'ads.account_connected', target_id: google_acc_id).exists?) ? passed += 1 : failed += 1)

owner_a_sess.post "#{base_a}/ad_campaigns",
                  params: {
                    ad_account_id: google_acc_id,
                    budget_allocation_id: budget_a.id,
                    name: 'Q4 Search Leads Campaign',
                    objective: 'leads',
                    total_budget_minor: 30_000_000,
                    daily_cap_minor: 5_000_000
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /ad_campaigns returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
camp_id = JSON.parse(owner_a_sess.response.body).dig('ad_campaign', 'id')
(assert_true('AuditEvent ads.campaign_created recorded', RevenueOS::AuditEvent.where(action: 'ads.campaign_created', target_id: camp_id).exists?) ? passed += 1 : failed += 1)

# Member cannot launch campaign
member_sess.post "#{base_a}/ad_campaigns/#{camp_id}/launch",
                 params: { idempotency_key: "launch-member-deny-#{suffix}", expected_approval_version: 1, explicit_human_approval: true }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /ad_campaigns/:id/launch denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# F2 budget denies launch when explicit_human_approval is false
owner_a_sess.post "#{base_a}/ad_campaigns/#{camp_id}/launch",
                  params: { idempotency_key: "launch-f2-no-approval-#{suffix}", expected_approval_version: 1, explicit_human_approval: false }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('F2 launch without explicit_human_approval denied with 403', owner_a_sess.response.status, 403) ? passed += 1 : failed += 1)
(assert_eq('Campaign stays draft after F2 denial', RevenueOS::Ads::AdCampaign.find(camp_id).status, 'draft') ? passed += 1 : failed += 1)

# F2 budget approves launch when explicit_human_approval is true
launch_key = "launch-f2-approved-#{suffix}"
owner_a_sess.post "#{base_a}/ad_campaigns/#{camp_id}/launch",
                  params: { idempotency_key: launch_key, expected_approval_version: 1, explicit_human_approval: true }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('F2 launch with explicit_human_approval succeeds with 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
launched_body = JSON.parse(owner_a_sess.response.body)['ad_campaign']
(assert_eq('Launched campaign status is active', launched_body['status'], 'active') ? passed += 1 : failed += 1)
(assert_eq('BudgetAllocation reserved_minor increased to 30_000_000', budget_a.reload.reserved_minor, 30_000_000) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ads.campaign_launched recorded', RevenueOS::AuditEvent.where(action: 'ads.campaign_launched', target_id: camp_id).exists?) ? passed += 1 : failed += 1)

# Exceeding available_minor is blocked (available is 20_000_000, request 25_000_000)
owner_a_sess.post "#{base_a}/ad_campaigns",
                  params: {
                    ad_account_id: google_acc_id,
                    budget_allocation_id: budget_a.id,
                    name: 'Overspend Attempt Campaign',
                    objective: 'conversions',
                    total_budget_minor: 25_000_000,
                    daily_cap_minor: 5_000_000
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
overspend_camp_id = JSON.parse(owner_a_sess.response.body).dig('ad_campaign', 'id')

owner_a_sess.post "#{base_a}/ad_campaigns/#{overspend_camp_id}/launch",
                  params: { idempotency_key: "launch-overspend-#{suffix}", expected_approval_version: 1, explicit_human_approval: true }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Launch exceeding available_minor blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# 5. Spend Reconciliation (commit_spend: true) -> Finance::Ledger debit + completed
puts "\n--- 4. Spend Reconciliation & Immutable Ledger Check ---"
owner_a_sess.post "#{base_a}/ad_campaigns/#{camp_id}/reconcile",
                  params: { idempotency_key: "reconcile-commit-#{suffix}", commit_spend: true }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('POST /ad_campaigns/:id/reconcile (commit_spend: true) returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
reconciled = JSON.parse(owner_a_sess.response.body)['ad_campaign']
(assert_eq('Reconciled campaign status is completed', reconciled['status'], 'completed') ? passed += 1 : failed += 1)
(assert_eq('Reconciled campaign spent_minor equals 30_000_000', reconciled['spent_minor'], 30_000_000) ? passed += 1 : failed += 1)

debit_entry = RevenueOS::Finance::LedgerEntry.find_by(
  customer_account: account_a,
  entry_type: 'credit_debit',
  idempotency_key: "reservation_commit:#{launch_key}"
)
(assert_true('Immutable Finance::LedgerEntry credit_debit posted (-30_000_000)', debit_entry.present? && debit_entry.amount_minor == -30_000_000) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ads.spend_reconciled recorded', RevenueOS::AuditEvent.where(action: 'ads.spend_reconciled', target_id: camp_id).exists?) ? passed += 1 : failed += 1)

# 6. Release flow (commit_spend: false) on a second smaller campaign
owner_a_sess.post "#{base_a}/ad_campaigns",
                  params: {
                    ad_account_id: google_acc_id,
                    budget_allocation_id: budget_a.id,
                    name: 'Cancelled Promo Campaign',
                    objective: 'awareness',
                    total_budget_minor: 5_000_000,
                    daily_cap_minor: 1_000_000
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
release_camp_id = JSON.parse(owner_a_sess.response.body).dig('ad_campaign', 'id')

owner_a_sess.post "#{base_a}/ad_campaigns/#{release_camp_id}/launch",
                  params: { idempotency_key: "launch-release-#{suffix}", expected_approval_version: 1, explicit_human_approval: true }.to_json,
                  headers: json_headers(owner_a_csrf)
owner_a_sess.post "#{base_a}/ad_campaigns/#{release_camp_id}/reconcile",
                  params: { idempotency_key: "reconcile-release-#{suffix}", commit_spend: false }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('POST /reconcile (commit_spend: false) returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('BudgetAllocation reserved_minor returns to 0 after release', budget_a.reload.reserved_minor, 0) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ads.spend_released recorded', RevenueOS::AuditEvent.where(action: 'ads.spend_released', target_id: release_camp_id).exists?) ? passed += 1 : failed += 1)

# 7. Cross-tenant isolation (Account B owner denied all Account A endpoints)
puts "\n--- 5. Cross-Tenant Isolation Checks ---"
owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

owner_b_sess.get "#{base_a}/ad_accounts", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Account B GET Account A /ad_accounts denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_b_sess.get "#{base_a}/ad_campaigns", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Account B GET Account A /ad_campaigns denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_b_sess.post "#{base_a}/ad_campaigns/#{overspend_camp_id}/launch",
                  params: { idempotency_key: "cross-tenant-launch-#{suffix}", expected_approval_version: 1, explicit_human_approval: true }.to_json,
                  headers: json_headers(owner_b_csrf)
(assert_eq('Account B POST Account A /ad_campaigns/:id/launch denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
