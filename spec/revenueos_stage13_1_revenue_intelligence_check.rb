# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R5 Stage 13.1:
# Revenue Intelligence, Attribution & Executive Briefing Backend.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

puts '=== DFS RevenueOS R5 Stage 13.1: Revenue Intelligence & Attribution Verification ==='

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
    email: "s131_#{tag}_#{suffix}@example.test",
    username: "s131_#{tag}_#{suffix}",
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

# 1. Setup synthetic accounts & workspaces
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')
suffix = SecureRandom.hex(3)

account_a = RevenueOS::CustomerAccount.create!(slug: "s131-acct-a-#{suffix}", name: 'Stage 13 Account A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s131-acct-b-#{suffix}", name: 'Stage 13 Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

biz_a1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s131-ws-a1-#{suffix}", name: 'Stage 13 WS A1').business
biz_a2 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s131-ws-a2-#{suffix}", name: 'Stage 13 WS A2').business
LeadIntelligence::Membership.create!(user: member_a, business: biz_a1, role: 'member')
biz_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: account_b, key: "s131-ws-b-#{suffix}", name: 'Stage 13 WS B').business

# 2. Empty workspace test (no divide-by-zero)
puts "\n--- 1. Empty Workspace & Fail-Closed Guard Checks ---"
empty_metrics = RevenueOS::Intelligence::MetricsService.compute(account: account_a, business: biz_a1)
(assert_eq('Empty workspace opportunities_total == 0', empty_metrics.dig(:pipeline, :opportunities_total), 0) ? passed += 1 : failed += 1)
(assert_eq('Empty workspace win_rate_pct == 0.0', empty_metrics.dig(:pipeline, :win_rate_pct), 0.0) ? passed += 1 : failed += 1)
(assert_eq('Empty workspace cac_minor is nil', empty_metrics.dig(:acquisition, :cac_minor), nil) ? passed += 1 : failed += 1)
(assert_eq('Empty workspace roas_ratio is nil', empty_metrics.dig(:acquisition, :roas_ratio), nil) ? passed += 1 : failed += 1)
(assert_eq('Empty workspace attribution_by_channel == {}', empty_metrics[:attribution_by_channel], {}) ? passed += 1 : failed += 1)
(assert_true('Empty workspace briefing has deterministic highlights', empty_metrics.dig(:briefing, :highlights).is_a?(Array) && empty_metrics.dig(:briefing, :highlights).size == 4) ? passed += 1 : failed += 1)

cross_denied = false
begin
  RevenueOS::Intelligence::MetricsService.compute(account: account_a, business: biz_b)
rescue RevenueOS::Intelligence::MetricsService::AuthorizationError
  cross_denied = true
end
(assert_true('MetricsService fails closed on mismatched account/business', cross_denied) ? passed += 1 : failed += 1)

# 3. Populate Workspace A1, plus decoy records in Workspace A2 and Account B
puts "\n--- 2. Populated Workspace KPIs & Cross-Workspace/Cross-Account Isolation ---"
# Opportunities in A1: 2 inbound_form, 1 referral, 1 manual (1 qualified, 2 converted, 1 new)
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_a, business: biz_a1, created_by_user: owner_a,
  source_channel: 'inbound_form', title: 'Opp 1', signal_text: 'Inbound lead 1', status: 'converted', score_total: 82
)
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_a, business: biz_a1, created_by_user: owner_a,
  source_channel: 'inbound_form', title: 'Opp 2', signal_text: 'Inbound lead 2', status: 'converted', score_total: 79
)
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_a, business: biz_a1, created_by_user: owner_a,
  source_channel: 'referral', title: 'Opp 3', signal_text: 'Referral lead', status: 'qualified', score_total: 88
)
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_a, business: biz_a1, created_by_user: owner_a,
  source_channel: 'manual', title: 'Opp 4', signal_text: 'Manual lead', status: 'new', score_total: 55
)

# Decoy opportunities in A2 & Account B
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_a, business: biz_a2, created_by_user: owner_a,
  source_channel: 'partner', title: 'Decoy A2', signal_text: 'Other WS', status: 'qualified', score_total: 70
)
RevenueOS::Discovery::Opportunity.create!(
  customer_account: account_b, business: biz_b, created_by_user: owner_b,
  source_channel: 'directory', title: 'Decoy B', signal_text: 'Other Account', status: 'qualified', score_total: 75
)

# Deals in A1:
# 2 won (40_000_000 + 20_000_000 = 60_000_000)
# 1 lost (15_000_000) -> win_rate_pct = 2/3 * 100 = 66.67
# 2 open (discovery 12_000_000 + proposal 8_000_000 = 20_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a1, owner_user: owner_a, title: 'Won 1', stage: 'won', currency: 'NGN', value_minor: 40_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a1, owner_user: owner_a, title: 'Won 2', stage: 'won', currency: 'NGN', value_minor: 20_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a1, owner_user: owner_a, title: 'Lost 1', stage: 'lost', currency: 'NGN', value_minor: 15_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a1, owner_user: owner_a, title: 'Open 1', stage: 'discovery', currency: 'NGN', value_minor: 12_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a1, owner_user: owner_a, title: 'Open 2', stage: 'proposal', currency: 'NGN', value_minor: 8_000_000)

# Decoy deals in A2 and Account B (must be excluded)
RevenueOS::Sales::Deal.create!(customer_account: account_a, business: biz_a2, owner_user: owner_a, title: 'Decoy A2 Won', stage: 'won', currency: 'NGN', value_minor: 99_000_000)
RevenueOS::Sales::Deal.create!(customer_account: account_b, business: biz_b, owner_user: owner_b, title: 'Decoy B Won', stage: 'won', currency: 'NGN', value_minor: 88_000_000)

# Ad campaigns in A1: 1 completed with 15_000_000 spent, 1 active with 0 spent
# -> total_ad_spend_minor = 15_000_000, cac_minor = 15_000_000 / 2 = 7_500_000, roas_ratio = 60_000_000 / 15_000_000 = 4.0
budget_a1 = RevenueOS::Finance::BudgetAllocation.create!(
  customer_account: account_a, business: biz_a1, name: 'A1 Ad Budget', currency: 'NGN',
  limit_minor: 50_000_000, financial_autonomy_level: 'F2', approval_version: 1, status: 'active'
)
ad_acc_a1 = RevenueOS::Ads::AdAccount.create!(
  customer_account: account_a, business: biz_a1, platform: 'meta',
  external_account_id: "meta_s131_#{suffix}", account_name: 'A1 Meta'
)
RevenueOS::Ads::AdCampaign.create!(
  customer_account: account_a, business: biz_a1, ad_account: ad_acc_a1,
  budget_allocation: budget_a1, created_by_user: owner_a,
  name: 'Completed Campaign', objective: 'leads', currency: 'NGN',
  total_budget_minor: 15_000_000, daily_cap_minor: 5_000_000, spent_minor: 15_000_000, status: 'completed'
)
RevenueOS::Ads::AdCampaign.create!(
  customer_account: account_a, business: biz_a1, ad_account: ad_acc_a1,
  budget_allocation: budget_a1, created_by_user: owner_a,
  name: 'Active Campaign', objective: 'traffic', currency: 'NGN',
  total_budget_minor: 10_000_000, daily_cap_minor: 2_000_000, spent_minor: 0, status: 'active'
)

# Decoy ad spend in Account B
budget_b = RevenueOS::Finance::BudgetAllocation.create!(
  customer_account: account_b, business: biz_b, name: 'B Ad Budget', currency: 'NGN',
  limit_minor: 50_000_000, financial_autonomy_level: 'F2', approval_version: 1, status: 'active'
)
ad_acc_b = RevenueOS::Ads::AdAccount.create!(
  customer_account: account_b, business: biz_b, platform: 'google',
  external_account_id: "gads_s131_b_#{suffix}", account_name: 'B Google'
)
RevenueOS::Ads::AdCampaign.create!(
  customer_account: account_b, business: biz_b, ad_account: ad_acc_b,
  budget_allocation: budget_b, created_by_user: owner_b,
  name: 'Decoy B Ad', objective: 'leads', currency: 'NGN',
  total_budget_minor: 30_000_000, daily_cap_minor: 5_000_000, spent_minor: 30_000_000, status: 'completed'
)

m = RevenueOS::Intelligence::MetricsService.compute(account: account_a, business: biz_a1)
(assert_eq('opportunities_total == 4 (excludes A2/B)', m.dig(:pipeline, :opportunities_total), 4) ? passed += 1 : failed += 1)
(assert_eq('opportunities_qualified == 1', m.dig(:pipeline, :opportunities_qualified), 1) ? passed += 1 : failed += 1)
(assert_eq('opportunities_converted == 2', m.dig(:pipeline, :opportunities_converted), 2) ? passed += 1 : failed += 1)
(assert_eq('deals_total == 5, deals_open == 2, deals_won == 2, deals_lost == 1', [m.dig(:pipeline, :deals_total), m.dig(:pipeline, :deals_open), m.dig(:pipeline, :deals_won), m.dig(:pipeline, :deals_lost)], [5, 2, 2, 1]) ? passed += 1 : failed += 1)
(assert_eq('open_pipeline_minor == 20_000_000', m.dig(:pipeline, :open_pipeline_minor), 20_000_000) ? passed += 1 : failed += 1)
(assert_eq('won_revenue_minor == 60_000_000 (excludes A2/B)', m.dig(:pipeline, :won_revenue_minor), 60_000_000) ? passed += 1 : failed += 1)
(assert_eq('win_rate_pct == 66.67', m.dig(:pipeline, :win_rate_pct), 66.67) ? passed += 1 : failed += 1)
(assert_eq('ad_campaigns_total == 2, ad_campaigns_active == 1', [m.dig(:acquisition, :ad_campaigns_total), m.dig(:acquisition, :ad_campaigns_active)], [2, 1]) ? passed += 1 : failed += 1)
(assert_eq('total_ad_spend_minor == 15_000_000 (excludes B)', m.dig(:acquisition, :total_ad_spend_minor), 15_000_000) ? passed += 1 : failed += 1)
(assert_eq('cac_minor == 7_500_000', m.dig(:acquisition, :cac_minor), 7_500_000) ? passed += 1 : failed += 1)
(assert_eq('roas_ratio == 4.0', m.dig(:acquisition, :roas_ratio), 4.0) ? passed += 1 : failed += 1)
(assert_eq('attribution_by_channel sorted deterministically', m[:attribution_by_channel], { 'inbound_form' => 2, 'manual' => 1, 'referral' => 1 }) ? passed += 1 : failed += 1)
(assert_true('attribution_by_channel keys are sorted', m[:attribution_by_channel].keys == %w[inbound_form manual referral]) ? passed += 1 : failed += 1)

# 4. API Endpoint & Authorization Checks
puts "\n--- 3. API Endpoint & Authorization Checks ---"
endpoint_a1 = "/api/v1/revenue_os/accounts/#{account_a.slug}/workspaces/#{biz_a1.key}/revenue_intelligence"

anon = ActionDispatch::Integration::Session.new(Rails.application)
anon.host! 'localhost'
anon.get endpoint_a1, headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /revenue_intelligence returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('Unauthenticated response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)

member_sess = sign_in_session(member_a)
member_sess.get endpoint_a1, headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Authorized member GET /revenue_intelligence returns 200', member_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_true('Authenticated response sets Cache-Control: no-store', member_sess.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)
body = JSON.parse(member_sess.response.body)
(assert_eq('Response workspace_key matches biz_a1', body['workspace_key'], biz_a1.key) ? passed += 1 : failed += 1)
(assert_eq('Response won_revenue_minor == 60_000_000', body.dig('metrics', 'pipeline', 'won_revenue_minor'), 60_000_000) ? passed += 1 : failed += 1)
(assert_eq('Response roas_ratio == 4.0', body.dig('metrics', 'acquisition', 'roas_ratio'), 4.0) ? passed += 1 : failed += 1)

owner_b_sess = sign_in_session(owner_b)
owner_b_sess.get endpoint_a1, headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Cross-tenant Account B GET Account A /revenue_intelligence denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
