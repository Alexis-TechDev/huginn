# frozen_string_literal: true

# End-to-End Cross-Release Smoke Test for DFS RevenueOS (R1 -> R6) — R7 Stage 16.1.
# Runs strictly inside the disposable PostgreSQL 18 test database (dfs423-test-pg / dfs1b_checks).

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'
require 'digest'

puts '=== DFS RevenueOS R7 Stage 16.1: Full-System E2E Smoke Test (R1 -> R6) ==='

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
    email: "s161_#{tag}_#{suffix}@example.test",
    username: "s161_#{tag}_#{suffix}",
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

suffix = SecureRandom.hex(3)
smoke_start_time = Time.current

# ==============================================================================
# R1: Multi-Tenant SaaS, Plans/Entitlements, Finance Ledger & F2 BudgetAllocation
# ==============================================================================
puts "\n--- R1: Multi-Tenant SaaS, Entitlements & Financial Core ---"
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')

account_a = RevenueOS::CustomerAccount.create!(slug: "s161-acct-a-#{suffix}", name: 'E2E Account A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s161-acct-b-#{suffix}", name: 'E2E Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

biz_a1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s161-ws-a1-#{suffix}", name: 'E2E Workspace A1').business
LeadIntelligence::Membership.create!(user: member_a, business: biz_a1, role: 'member')
biz_b1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: account_b, key: "s161-ws-b1-#{suffix}", name: 'E2E Workspace B1').business

feat = RevenueOS::Feature.find_or_create_by!(key: "s161_ai_suite_#{suffix}") do |f|
  f.name = 'E2E AI Suite'
  f.category = 'ai'
  f.active = true
end
plan = RevenueOS::SubscriptionPlan.create!(code: "s161_pro_#{suffix}", name: 'E2E Pro', active: true)
plan_v1 = RevenueOS::PlanVersion.create!(
  subscription_plan: plan, version_number: 1, currency: 'NGN',
  monthly_price_minor: 15_000_000, annual_price_minor: 153_000_000,
  business_limit: 5, feature_keys: [feat.key], published: true
)
RevenueOS::AccountSubscription.create!(
  customer_account: account_a, plan_version: plan_v1,
  billing_cycle: 'monthly', status: 'active', starts_at: Time.current, ends_at: 30.days.from_now
)

RevenueOS::Finance::Ledger.post!(
  account: account_a, business: biz_a1, entry_type: 'credit_grant',
  amount_minor: 50_000_000, currency: 'NGN', idempotency_key: "s161-grant-#{suffix}"
)
budget_a = RevenueOS::Finance::BudgetAllocation.create!(
  customer_account: account_a, business: biz_a1, name: 'E2E F2 Ad Budget',
  currency: 'NGN', limit_minor: 50_000_000, financial_autonomy_level: 'F2',
  approval_version: 1, status: 'active'
)

# Decoy Account B won deal & ad spend (must never leak into Account A metrics)
RevenueOS::Sales::Deal.create!(
  customer_account: account_b, business: biz_b1, owner_user: owner_b,
  title: 'Decoy Account B Won', stage: 'won', currency: 'NGN', value_minor: 99_000_000
)

owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
member_a_sess, member_a_csrf = sign_in_session(member_a)
owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

acct_a_base = "/api/v1/revenue_os/accounts/#{account_a.slug}"
ws_a1_base = "#{acct_a_base}/workspaces/#{biz_a1.key}"

owner_a_sess.get "#{acct_a_base}/billing_summary", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('R1: GET /billing_summary returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('R1: Credit balance is 50_000_000 minor', JSON.parse(owner_a_sess.response.body).dig('credits', 'balance_minor'), 50_000_000) ? passed += 1 : failed += 1)

# ==============================================================================
# R2: Business Brain & AI Workforce TaskRun
# ==============================================================================
puts "\n--- R2: Business Brain & AI Workforce ---"
owner_a_sess.patch "#{ws_a1_base}/brain",
                   params: {
                     industry: 'Real Estate',
                     target_market: 'Port Harcourt Rivers State',
                     value_proposition: 'Verified title commercial plots',
                     brand_voice: 'Executive and transparent',
                     ai_autonomy_level: 'A1'
                   }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('R2: PATCH /brain returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/brain/entries",
                  params: { category: 'offer', title: 'Approved Commercial Plot', content: 'Verified C of O plots in Port Harcourt.' }.to_json,
                  headers: json_headers(owner_a_csrf)
approved_entry_id = JSON.parse(owner_a_sess.response.body).dig('entry', 'id')
owner_a_sess.post "#{ws_a1_base}/brain/entries/#{approved_entry_id}/approve", headers: json_headers(owner_a_csrf)
(assert_eq('R2: Approve Brain entry returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/brain/entries",
                  params: { category: 'offer', title: 'Unapproved Draft Secret', content: 'DRAFT_ONLY_SECRET_DO_NOT_GROUND' }.to_json,
                  headers: json_headers(owner_a_csrf)

worker_role = RevenueOS::AI::WorkerRole.find_or_create_by!(key: "s161_researcher_#{suffix}") do |r|
  r.name = 'E2E Sales Researcher'
  r.department = 'sales'
  r.min_autonomy_level = 'A1'
  r.active = true
end

member_a_sess.post "#{ws_a1_base}/ai_tasks",
                   params: { worker_role_key: worker_role.key, task_type: 'account_brief', input_payload: { target: 'Okafor Holdings' } }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R2: Member POST /ai_tasks returns 201', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)
task_body = JSON.parse(member_a_sess.response.body)['ai_task']
task_id = task_body['id']
snap_json = task_body['brain_context_snapshot'].to_json
(assert_true('R2: TaskRun snapshot includes approved entry and excludes draft', snap_json.include?('Approved Commercial Plot') && !snap_json.include?('DRAFT_ONLY_SECRET_DO_NOT_GROUND')) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/ai_tasks/#{task_id}/approve", headers: json_headers(owner_a_csrf)
(assert_eq('R2: Owner approves AI TaskRun (200)', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

# ==============================================================================
# R4 (Inbound) -> R2 (Opportunity Discovery)
# ==============================================================================
puts "\n--- R4 -> R2: Inbound Campaign, Funnel & Atomic Lead Capture ---"
owner_a_sess.post "#{ws_a1_base}/campaigns",
                  params: { name: 'Q4 Port Harcourt Commercial', channel: 'organic_search', objective: 'lead_generation', budget_minor: 10_000_000 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R4: POST /campaigns returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
mkt_campaign_id = JSON.parse(owner_a_sess.response.body).dig('campaign', 'id')

owner_a_sess.post "#{ws_a1_base}/funnels",
                  params: {
                    campaign_id: mkt_campaign_id, slug: "ph-commercial-#{suffix}", name: 'PH Commercial Plots',
                    funnel_type: 'landing_page', headline: 'Verified Title Plots in Port Harcourt', cta_text: 'Request Quote'
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R4: POST /funnels returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
funnel_id = JSON.parse(owner_a_sess.response.body).dig('funnel', 'id')

owner_a_sess.post "#{ws_a1_base}/funnels/#{funnel_id}/publish", headers: json_headers(owner_a_csrf)
(assert_eq('R4: POST /funnels/:id/publish returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

member_a_sess.post "#{ws_a1_base}/funnels/#{funnel_id}/submissions",
                   params: {
                     prospect_name: 'Ngozi Eze', prospect_company: 'Eze Logistics',
                     prospect_email: 'ngozi@ezelogistics.test', location_text: 'Port Harcourt Rivers State',
                     message: 'Urgent RFP for verified commercial plots this week with approved budget.'
                   }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R4->R2: POST /funnels/:id/submissions returns 201', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)
opp_body = JSON.parse(member_a_sess.response.body)['opportunity']
opp_id = opp_body['id']
(assert_eq('R4->R2: Captured Opportunity source_channel == inbound_form', opp_body['source_channel'], 'inbound_form') ? passed += 1 : failed += 1)
(assert_true('R4->R2: Captured Opportunity score_total in 1..95', opp_body['score_total'].to_i.between?(1, 95)) ? passed += 1 : failed += 1)

# ==============================================================================
# R3: Sales Pipeline, Draft Note, Offering, Appointment, Proposal -> Won Deal
# ==============================================================================
puts "\n--- R3: Sales Pipeline & Conversion Suite ---"
owner_a_sess.post "#{ws_a1_base}/opportunities/#{opp_id}/qualify", headers: json_headers(owner_a_csrf)
(assert_eq('R3: Qualify Opportunity returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/deals/convert_opportunity",
                  params: { opportunity_id: opp_id, value_minor: 60_000_000, currency: 'NGN' }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R3: Convert Opportunity to Deal returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
deal_id = JSON.parse(owner_a_sess.response.body).dig('deal', 'id')

member_a_sess.post "#{ws_a1_base}/deals/#{deal_id}/notes",
                   params: { note_type: 'draft_whatsapp', body: 'Draft follow-up confirming inspection slot.' }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R3: Append draft_whatsapp EngagementNote returns 201', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/offerings",
                  params: { sku_code: "PLOT-PH-#{suffix}", name: 'Commercial 2-Plot Bundle', category: 'property', unit_price_minor: 60_000_000 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R3: POST /offerings returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)

member_a_sess.post "#{ws_a1_base}/appointments",
                   params: { deal_id: deal_id, title: 'Site Inspection', appointment_type: 'inspection', scheduled_at: 2.days.from_now.iso8601 }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R3: POST /appointments returns 201', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)
appt_id = JSON.parse(member_a_sess.response.body).dig('appointment', 'id')

member_a_sess.patch "#{ws_a1_base}/appointments/#{appt_id}/status",
                    params: { status: 'completed' }.to_json,
                    headers: json_headers(member_a_csrf)
(assert_eq('R3: Complete Appointment returns 200', member_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/proposals",
                  params: { deal_id: deal_id, title: 'Commercial Plot Proposal', total_minor: 60_000_000, line_items: [{ name: '2-Plot Bundle', qty: 1, unit_minor: 60_000_000 }] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R3: POST /proposals returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
prop_id = JSON.parse(owner_a_sess.response.body).dig('proposal', 'id')

owner_a_sess.patch "#{ws_a1_base}/proposals/#{prop_id}/status",
                   params: { status: 'accepted' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('R3: Accept Proposal returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{ws_a1_base}/deals/#{deal_id}/stage",
                   params: { stage: 'won' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('R3: Transition Deal to won returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

# ==============================================================================
# R4 (Content Studio): Draft -> Block Schedule -> Approve -> Schedule
# ==============================================================================
puts "\n--- R4: AI Content Studio ---"
member_a_sess.post "#{ws_a1_base}/content_assets",
                   params: { campaign_id: mkt_campaign_id, content_type: 'social_post', channel: 'linkedin', topic: 'Port Harcourt Commercial Title Verification' }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R4: Generate ContentAsset draft returns 201', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)
asset_id = JSON.parse(member_a_sess.response.body).dig('content_asset', 'id')

owner_a_sess.post "#{ws_a1_base}/content_assets/#{asset_id}/schedule",
                  params: { scheduled_for: 2.days.from_now.iso8601 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R4: Scheduling unapproved draft blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/content_assets/#{asset_id}/approve", headers: json_headers(owner_a_csrf)
(assert_eq('R4: Approve ContentAsset returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/content_assets/#{asset_id}/schedule",
                  params: { scheduled_for: 2.days.from_now.iso8601 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R4: Schedule approved ContentAsset returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

# ==============================================================================
# R5: Paid Acquisition (SpendingGuard) -> Revenue Intelligence
# ==============================================================================
puts "\n--- R5: Paid Acquisition, SpendingGuard & Revenue Intelligence ---"
owner_a_sess.post "#{ws_a1_base}/ad_accounts",
                  params: { platform: 'meta', external_account_id: "act_s161_#{suffix}", account_name: 'E2E Meta Ads' }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R5: Connect AdAccount returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
ad_acc_id = JSON.parse(owner_a_sess.response.body).dig('ad_account', 'id')

owner_a_sess.post "#{ws_a1_base}/ad_campaigns",
                  params: {
                    ad_account_id: ad_acc_id, budget_allocation_id: budget_a.id,
                    name: 'E2E Paid Search', objective: 'leads', total_budget_minor: 15_000_000, daily_cap_minor: 5_000_000
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R5: Create draft AdCampaign returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
ad_camp_id = JSON.parse(owner_a_sess.response.body).dig('ad_campaign', 'id')

owner_a_sess.post "#{ws_a1_base}/ad_campaigns/#{ad_camp_id}/launch",
                  params: { idempotency_key: "s161-deny-#{suffix}", expected_approval_version: 1, explicit_human_approval: false }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R5: F2 launch without explicit_human_approval denied with 403', owner_a_sess.response.status, 403) ? passed += 1 : failed += 1)

launch_key = "s161-launch-#{suffix}"
owner_a_sess.post "#{ws_a1_base}/ad_campaigns/#{ad_camp_id}/launch",
                  params: { idempotency_key: launch_key, expected_approval_version: 1, explicit_human_approval: true }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R5: F2 launch with explicit_human_approval succeeds (200)', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/ad_campaigns/#{ad_camp_id}/reconcile",
                  params: { idempotency_key: "s161-reconcile-#{suffix}", commit_spend: true }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R5: Reconcile spend (commit_spend: true) returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('R5: Finance::Ledger balance reduced to 35_000_000', RevenueOS::Finance::Ledger.balance_minor(account: account_a, currency: 'NGN'), 35_000_000) ? passed += 1 : failed += 1)

owner_a_sess.get "#{ws_a1_base}/revenue_intelligence", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('R5: GET /revenue_intelligence returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
ri = JSON.parse(owner_a_sess.response.body)['metrics']
(assert_eq('R5: won_revenue_minor == 60_000_000 (excludes Account B decoy)', ri.dig('pipeline', 'won_revenue_minor'), 60_000_000) ? passed += 1 : failed += 1)
(assert_eq('R5: total_ad_spend_minor == 15_000_000', ri.dig('acquisition', 'total_ad_spend_minor'), 15_000_000) ? passed += 1 : failed += 1)
(assert_eq('R5: cac_minor == 15_000_000, roas_ratio == 4.0, win_rate_pct == 100.0', [ri.dig('acquisition', 'cac_minor'), ri.dig('acquisition', 'roas_ratio'), ri.dig('pipeline', 'win_rate_pct')], [15_000_000, 4.0, 100.0]) ? passed += 1 : failed += 1)
(assert_eq('R5: attribution_by_channel == { "inbound_form" => 1 }', ri['attribution_by_channel'], { 'inbound_form' => 1 }) ? passed += 1 : failed += 1)

# ==============================================================================
# R6: Customer Success, Voice AI, White-Label, Marketplace, API Keys & Webhooks
# ==============================================================================
puts "\n--- R6: Customer Success, Voice AI & Ecosystem Suite ---"
owner_a_sess.post "#{ws_a1_base}/renewals",
                  params: { deal_id: deal_id, renewal_date: (Date.today + 90).iso8601, health_score: 90 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R6: Create Renewal from won deal returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
renewal_id = JSON.parse(owner_a_sess.response.body).dig('renewal', 'id')

member_a_sess.post "#{ws_a1_base}/expansion_signals",
                   params: {
                     renewal_id: renewal_id, signal_type: 'referral', title: 'Referral Commercial Plot',
                     prospect_name: 'Tunde Adeyemi', location_text: 'Port Harcourt Rivers State',
                     signal_text: 'Urgent quote needed for verified plots this month.'
                   }.to_json,
                   headers: json_headers(member_a_csrf)
sig_id = JSON.parse(member_a_sess.response.body).dig('expansion_signal', 'id')

owner_a_sess.post "#{ws_a1_base}/expansion_signals/#{sig_id}/convert", headers: json_headers(owner_a_csrf)
(assert_eq('R6: Convert referral ExpansionSignal returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
(assert_eq('R6: Referral signal creates Opportunity with source_channel == referral', JSON.parse(owner_a_sess.response.body).dig('opportunity', 'source_channel'), 'referral') ? passed += 1 : failed += 1)

member_a_sess.post "#{ws_a1_base}/voice_call_logs",
                   params: { direction: 'outbound_authorized', consent_recorded: false, duration_seconds: 60, disposition: 'completed', transcript_summary: 'No consent' }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R6: Unconsented outbound_authorized VoiceCallLog blocked with 403', member_a_sess.response.status, 403) ? passed += 1 : failed += 1)

member_a_sess.post "#{ws_a1_base}/voice_call_logs",
                   params: { renewal_id: renewal_id, direction: 'outbound_authorized', consent_recorded: true, duration_seconds: 180, disposition: 'completed', transcript_summary: 'Consented check-in' }.to_json,
                   headers: json_headers(member_a_csrf)
(assert_eq('R6: Consented outbound_authorized VoiceCallLog succeeds (201)', member_a_sess.response.status, 201) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{acct_a_base}/white_label_profile",
                   params: { brand_name: 'E2E Luxury Brand', primary_color_hex: '#C9A227', accent_color_hex: '#111111' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('R6: Configure WhiteLabelProfile returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/marketplace_templates",
                  params: { slug: "e2e-playbook-#{suffix}", title: 'E2E Playbook', category: 'brain_playbook', visibility: 'marketplace', payload: { version: 1 } }.to_json,
                  headers: json_headers(owner_a_csrf)
tpl_id = JSON.parse(owner_a_sess.response.body).dig('marketplace_template', 'id')
owner_a_sess.post "#{ws_a1_base}/marketplace_templates/#{tpl_id}/publish", headers: json_headers(owner_a_csrf)
(assert_eq('R6: Publish MarketplaceTemplate returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
owner_a_sess.post "#{ws_a1_base}/marketplace_templates/#{tpl_id}/install", headers: json_headers(owner_a_csrf)
(assert_eq('R6: Install MarketplaceTemplate returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/api_keys",
                  params: { name: 'E2E Key', scopes: %w[metrics:read opportunities:read] }.to_json,
                  headers: json_headers(owner_a_csrf)
key_body = JSON.parse(owner_a_sess.response.body)
api_key_id = key_body.dig('api_key', 'id')
raw_api_key = key_body['plaintext_key']
(assert_eq('R6: ApiKeyAuthenticator accepts newly issued key', RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate(raw_api_key)&.id, api_key_id) ? passed += 1 : failed += 1)
owner_a_sess.post "#{ws_a1_base}/api_keys/#{api_key_id}/revoke", headers: json_headers(owner_a_csrf)
(assert_eq('R6: ApiKeyAuthenticator rejects revoked key (nil)', RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate(raw_api_key), nil) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/webhook_endpoints",
                  params: { url: 'http://127.0.0.1/ssrf', events: ['deal.won'] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R6: WebhookEndpoint rejects http://127.0.0.1 with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/webhook_endpoints",
                  params: { url: 'https://hooks.e2e.example/events', events: ['deal.won'] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('R6: Register SSRF-safe HTTPS WebhookEndpoint returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
raw_wh_secret = JSON.parse(owner_a_sess.response.body)['signing_secret']

# ==============================================================================
# Cross-Tenant Isolation (Account B -> 403 across R1-R6) & Secret Hygiene
# ==============================================================================
puts "\n--- Cross-Tenant Isolation (14 R1-R6 Endpoints) & Secret Hygiene ---"
cross_tenant_paths = [
  "#{acct_a_base}/billing_summary",
  "#{ws_a1_base}/brain",
  "#{ws_a1_base}/ai_tasks",
  "#{ws_a1_base}/opportunities",
  "#{ws_a1_base}/deals",
  "#{ws_a1_base}/proposals",
  "#{ws_a1_base}/campaigns",
  "#{ws_a1_base}/funnels",
  "#{ws_a1_base}/content_assets",
  "#{ws_a1_base}/ad_campaigns",
  "#{ws_a1_base}/revenue_intelligence",
  "#{ws_a1_base}/renewals",
  "#{ws_a1_base}/api_keys",
  "#{ws_a1_base}/webhook_endpoints"
]
cross_all_403 = cross_tenant_paths.all? do |path|
  owner_b_sess.get path, headers: { 'HTTP_ACCEPT' => 'application/json' }
  owner_b_sess.response.status == 403
end
(assert_true('Account B receives 403 across all 14 representative R1-R6 Account A endpoints', cross_all_403) ? passed += 1 : failed += 1)

owner_a_sess.get "#{ws_a1_base}/api_keys", headers: { 'HTTP_ACCEPT' => 'application/json' }
keys_get_body = owner_a_sess.response.body
owner_a_sess.get "#{ws_a1_base}/webhook_endpoints", headers: { 'HTTP_ACCEPT' => 'application/json' }
wh_get_body = owner_a_sess.response.body

secret_leaked_in_get = keys_get_body.include?(raw_api_key) ||
                       keys_get_body.include?('token_digest') ||
                       keys_get_body.include?('plaintext_key') ||
                       wh_get_body.include?(raw_wh_secret) ||
                       wh_get_body.include?('signing_secret_digest') ||
                       wh_get_body.include?('signing_secret"')
(assert_eq('Zero plaintext secrets or digests exposed in GET /api_keys or /webhook_endpoints', secret_leaked_in_get, false) ? passed += 1 : failed += 1)

audit_blob = RevenueOS::AuditEvent.where(customer_account: account_a).where('created_at >= ?', smoke_start_time).pluck(:metadata).to_json
secret_leaked_in_audit = audit_blob.include?(raw_api_key) ||
                         audit_blob.include?(Digest::SHA256.hexdigest(raw_api_key)) ||
                         audit_blob.include?(raw_wh_secret) ||
                         audit_blob.include?(Digest::SHA256.hexdigest(raw_wh_secret))
(assert_eq('Zero plaintext secrets or digests stored in AuditEvent metadata', secret_leaked_in_audit, false) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
