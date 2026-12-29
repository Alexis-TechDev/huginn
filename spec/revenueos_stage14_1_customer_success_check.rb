# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R6 Stage 14.1:
# Customer Success, Renewals, Expansion Signals & Authorized Voice AI Call Logs Backend.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

puts '=== DFS RevenueOS R6 Stage 14.1: Customer Success & Voice AI Governance Verification ==='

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
    email: "s141_#{tag}_#{suffix}@example.test",
    username: "s141_#{tag}_#{suffix}",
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

# 1. Setup synthetic accounts, users, workspaces, deals, and Business Brain
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')
suffix = SecureRandom.hex(3)

account_a = RevenueOS::CustomerAccount.create!(slug: "s141-acct-a-#{suffix}", name: 'Stage 14 Account A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s141-acct-b-#{suffix}", name: 'Stage 14 Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

biz_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s141-ws-a-#{suffix}", name: 'Stage 14 WS A').business
LeadIntelligence::Membership.create!(user: member_a, business: biz_a, role: 'member')
biz_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: account_b, key: "s141-ws-b-#{suffix}", name: 'Stage 14 WS B').business

won_deal_a = RevenueOS::Sales::Deal.create!(
  customer_account: account_a, business: biz_a, owner_user: owner_a,
  title: 'Enterprise Retainer Won', stage: 'won', currency: 'NGN', value_minor: 25_000_000
)
open_deal_a = RevenueOS::Sales::Deal.create!(
  customer_account: account_a, business: biz_a, owner_user: owner_a,
  title: 'Open Discovery Deal', stage: 'discovery', currency: 'NGN', value_minor: 10_000_000
)
won_deal_b = RevenueOS::Sales::Deal.create!(
  customer_account: account_b, business: biz_b, owner_user: owner_b,
  title: 'Account B Won Deal', stage: 'won', currency: 'NGN', value_minor: 12_000_000
)

brain_a = RevenueOS::Brain::Profile.create!(
  customer_account: account_a, business: biz_a,
  industry: 'Real Estate', target_market: 'Port Harcourt Rivers State',
  value_proposition: 'Verified title commercial plots', brand_voice: 'Executive',
  ai_autonomy_level: 'A0'
)
brain_a.entries.create!(
  customer_account: account_a, business: biz_a, category: 'brand_guideline',
  title: 'Approved Voice Script', content: 'Always confirm consent before discussion.',
  status: 'approved', created_by_user: owner_a, approved_by_user: owner_a, approved_at: Time.current
)
brain_a.entries.create!(
  customer_account: account_a, business: biz_a, category: 'offer',
  title: 'Unapproved Draft Offer', content: 'Must not appear in voice snapshot.',
  status: 'draft', created_by_user: owner_a
)

# 2. Model & Constraint Checks
puts "\n--- 1. Model & PG Constraint Checks ---"
bad_health = RevenueOS::Success::Renewal.new(
  customer_account: account_a, business: biz_a, deal: won_deal_a, owner_user: owner_a,
  contract_value_minor: 25_000_000, health_score: 120, renewal_date: Date.today + 30
)
(assert_eq('Reject renewal health_score > 100', bad_health.valid?, false) ? passed += 1 : failed += 1)

non_won_renewal = RevenueOS::Success::Renewal.new(
  customer_account: account_a, business: biz_a, deal: open_deal_a, owner_user: owner_a,
  contract_value_minor: 10_000_000, health_score: 80, renewal_date: Date.today + 30
)
(assert_eq('Reject renewal anchored to non-won deal', non_won_renewal.valid?, false) ? passed += 1 : failed += 1)

cross_renewal = RevenueOS::Success::Renewal.new(
  customer_account: account_a, business: biz_a, deal: won_deal_b, owner_user: owner_a,
  contract_value_minor: 12_000_000, health_score: 80, renewal_date: Date.today + 30
)
(assert_eq('Reject cross-account deal on Renewal', cross_renewal.valid?, false) ? passed += 1 : failed += 1)

neg_signal = RevenueOS::Success::ExpansionSignal.new(
  customer_account: account_a, business: biz_a, created_by_user: owner_a,
  signal_type: 'upsell', title: 'Neg', signal_text: 'Invalid value', estimated_value_minor: -100
)
(assert_eq('Reject negative estimated_value_minor on ExpansionSignal', neg_signal.valid?, false) ? passed += 1 : failed += 1)

unconsented_call = RevenueOS::Success::VoiceCallLog.new(
  customer_account: account_a, business: biz_a, created_by_user: owner_a,
  direction: 'outbound_authorized', consent_recorded: false, autonomy_level_snapshot: 'A1',
  duration_seconds: 120, disposition: 'completed', transcript_summary: 'Summary', created_at: Time.current
)
(assert_eq('Reject outbound_authorized VoiceCallLog without consent', unconsented_call.valid?, false) ? passed += 1 : failed += 1)

bad_duration = RevenueOS::Success::VoiceCallLog.new(
  customer_account: account_a, business: biz_a, created_by_user: owner_a,
  direction: 'inbound', consent_recorded: false, autonomy_level_snapshot: 'A1',
  duration_seconds: 9999, disposition: 'completed', transcript_summary: 'Too long', created_at: Time.current
)
(assert_eq('Reject VoiceCallLog duration_seconds > 7200', bad_duration.valid?, false) ? passed += 1 : failed += 1)

# 3. API Auth & Lifecycle Checks
puts "\n--- 2. Unauthenticated, Renewal Lifecycle & Member Auth Checks ---"
base_a = "/api/v1/revenue_os/accounts/#{account_a.slug}/workspaces/#{biz_a.key}"

anon = ActionDispatch::Integration::Session.new(Rails.application)
anon.host! 'localhost'
anon.get "#{base_a}/renewals", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /renewals returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('Unauthenticated response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)

owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
member_sess, member_csrf = sign_in_session(member_a)

# Member denied creating renewal
member_sess.post "#{base_a}/renewals",
                 params: { deal_id: won_deal_a.id, renewal_date: (Date.today + 60).iso8601 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /renewals denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Owner creates renewal from won deal
owner_a_sess.post "#{base_a}/renewals",
                  params: { deal_id: won_deal_a.id, renewal_date: (Date.today + 60).iso8601, health_score: 82 }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /renewals returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
renewal_id = JSON.parse(owner_a_sess.response.body).dig('renewal', 'id')
(assert_true('AuditEvent success.renewal_created recorded', RevenueOS::AuditEvent.where(action: 'success.renewal_created', target_id: renewal_id).exists?) ? passed += 1 : failed += 1)

# Member denied updating renewal status
member_sess.patch "#{base_a}/renewals/#{renewal_id}/status",
                  params: { status: 'at_risk' }.to_json,
                  headers: json_headers(member_csrf)
(assert_eq('Member PATCH /renewals/:id/status denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Owner transitions active -> at_risk -> renewed, then double transition blocked
owner_a_sess.patch "#{base_a}/renewals/#{renewal_id}/status",
                   params: { status: 'at_risk', health_score: 55 }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Owner transitions renewal active -> at_risk (200)', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{base_a}/renewals/#{renewal_id}/status",
                   params: { status: 'renewed', health_score: 92 }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Owner transitions renewal at_risk -> renewed (200)', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
renewed_body = JSON.parse(owner_a_sess.response.body)['renewal']
(assert_true('Renewed renewal sets decided_at', renewed_body['decided_at'].present?) ? passed += 1 : failed += 1)
(assert_true('AuditEvent success.renewal_status_updated recorded', RevenueOS::AuditEvent.where(action: 'success.renewal_status_updated', target_id: renewal_id).exists?) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{base_a}/renewals/#{renewal_id}/status",
                   params: { status: 'churned' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Double transition on terminal renewed renewal blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# 4. Expansion Signals & Conversion
puts "\n--- 3. Expansion Signal Creation, Conversion & Dismissal ---"
member_sess.post "#{base_a}/expansion_signals",
                 params: {
                   renewal_id: renewal_id,
                   signal_type: 'referral',
                   title: 'Sister Company Plot Acquisition Referral',
                   prospect_name: 'Chidi Okafor',
                   prospect_company: 'Okafor Logistics',
                   location_text: 'Port Harcourt Rivers State',
                   signal_text: 'Urgent RFP for verified title commercial plots this month with approved budget.',
                   estimated_value_minor: 40_000_000
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /expansion_signals (referral) returns 201', member_sess.response.status, 201) ? passed += 1 : failed += 1)
ref_signal_id = JSON.parse(member_sess.response.body).dig('expansion_signal', 'id')
(assert_true('AuditEvent success.expansion_created recorded', RevenueOS::AuditEvent.where(action: 'success.expansion_created', target_id: ref_signal_id).exists?) ? passed += 1 : failed += 1)

member_sess.post "#{base_a}/expansion_signals",
                 params: {
                   signal_type: 'upsell',
                   title: 'Additional Facility Add-on',
                   signal_text: 'Client asked about pricing for extra warehouse plot.',
                   estimated_value_minor: 15_000_000
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /expansion_signals (upsell) returns 201', member_sess.response.status, 201) ? passed += 1 : failed += 1)
upsell_signal_id = JSON.parse(member_sess.response.body).dig('expansion_signal', 'id')

# Member denied convert & dismiss
member_sess.post "#{base_a}/expansion_signals/#{ref_signal_id}/convert", headers: json_headers(member_csrf)
(assert_eq('Member POST /expansion_signals/:id/convert denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

member_sess.post "#{base_a}/expansion_signals/#{upsell_signal_id}/dismiss", headers: json_headers(member_csrf)
(assert_eq('Member POST /expansion_signals/:id/dismiss denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Owner converts referral signal -> scored Opportunity with source_channel == 'referral'
owner_a_sess.post "#{base_a}/expansion_signals/#{ref_signal_id}/convert", headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /expansion_signals/:id/convert returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
conv_body = JSON.parse(owner_a_sess.response.body)
(assert_eq('Converted Opportunity source_channel is referral', conv_body.dig('opportunity', 'source_channel'), 'referral') ? passed += 1 : failed += 1)
(assert_true('Converted Opportunity score_total > 0', conv_body.dig('opportunity', 'score_total').to_i > 0) ? passed += 1 : failed += 1)
(assert_true('AuditEvent success.expansion_converted recorded', RevenueOS::AuditEvent.where(action: 'success.expansion_converted', target_id: ref_signal_id).exists?) ? passed += 1 : failed += 1)

# Double convert blocked
owner_a_sess.post "#{base_a}/expansion_signals/#{ref_signal_id}/convert", headers: json_headers(owner_a_csrf)
(assert_eq('Double convert on converted signal blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# Owner dismisses upsell signal
owner_a_sess.post "#{base_a}/expansion_signals/#{upsell_signal_id}/dismiss", headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /expansion_signals/:id/dismiss returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('Dismissed signal status == dismissed', JSON.parse(owner_a_sess.response.body).dig('expansion_signal', 'status'), 'dismissed') ? passed += 1 : failed += 1)
(assert_true('AuditEvent success.expansion_dismissed recorded', RevenueOS::AuditEvent.where(action: 'success.expansion_dismissed', target_id: upsell_signal_id).exists?) ? passed += 1 : failed += 1)

# 5. Voice AI Call Log Governance (A0, consent, immutability, approved-only Brain snapshot)
puts "\n--- 4. Voice AI Call Log Governance & Immutability Checks ---"
# A0 workspace blocks voice call logging
member_sess.post "#{base_a}/voice_call_logs",
                 params: {
                   direction: 'inbound', consent_recorded: true, duration_seconds: 180,
                   disposition: 'completed', transcript_summary: 'Inbound renewal check-in.'
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('A0 workspace blocks POST /voice_call_logs with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Upgrade Brain autonomy to A1
brain_a.update!(ai_autonomy_level: 'A1')

# Unconsented outbound_authorized blocked with 403
member_sess.post "#{base_a}/voice_call_logs",
                 params: {
                   direction: 'outbound_authorized', consent_recorded: false, duration_seconds: 95,
                   disposition: 'follow_up_needed', transcript_summary: 'Unconsented attempt.'
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('A1 workspace blocks unconsented outbound_authorized with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Consented outbound_authorized succeeds (201) with approved-only Brain snapshot
member_sess.post "#{base_a}/voice_call_logs",
                 params: {
                   deal_id: won_deal_a.id, renewal_id: renewal_id,
                   direction: 'outbound_authorized', consent_recorded: true, duration_seconds: 240,
                   disposition: 'completed', transcript_summary: 'Consented renewal follow-up call.'
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('A1 workspace allows consented outbound_authorized (201)', member_sess.response.status, 201) ? passed += 1 : failed += 1)
call_body = JSON.parse(member_sess.response.body)['voice_call_log']
call_id = call_body['id']
snap_entries = call_body.dig('brain_context_snapshot', 'approved_entries') || []
(assert_eq('VoiceCallLog snapshot includes only 1 approved Brain entry (excludes draft)', snap_entries.size, 1) ? passed += 1 : failed += 1)
(assert_eq('VoiceCallLog autonomy_level_snapshot == A1', call_body['autonomy_level_snapshot'], 'A1') ? passed += 1 : failed += 1)
(assert_true('AuditEvent success.voice_call_logged recorded', RevenueOS::AuditEvent.where(action: 'success.voice_call_logged', target_id: call_id).exists?) ? passed += 1 : failed += 1)

# Inbound call succeeds (201)
member_sess.post "#{base_a}/voice_call_logs",
                 params: {
                   direction: 'inbound', consent_recorded: false, duration_seconds: 120,
                   disposition: 'escalated_human', transcript_summary: 'Customer called asking for account manager.'
                 }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('A1 workspace allows inbound call log (201)', member_sess.response.status, 201) ? passed += 1 : failed += 1)

# VoiceCallLog immutability (update & destroy raise ReadOnlyRecord)
persisted_call = RevenueOS::Success::VoiceCallLog.find(call_id)
update_blocked = false
destroy_blocked = false
begin
  persisted_call.update!(transcript_summary: 'Tampered')
rescue ActiveRecord::ReadOnlyRecord
  update_blocked = true
end
begin
  persisted_call.destroy!
rescue ActiveRecord::ReadOnlyRecord
  destroy_blocked = true
end
(assert_true('VoiceCallLog blocks update! with ReadOnlyRecord', update_blocked) ? passed += 1 : failed += 1)
(assert_true('VoiceCallLog blocks destroy! with ReadOnlyRecord', destroy_blocked) ? passed += 1 : failed += 1)

# 6. Cross-Tenant Isolation (Account B owner denied all Account A endpoints)
puts "\n--- 5. Cross-Tenant Isolation Checks ---"
owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

owner_b_sess.get "#{base_a}/renewals", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Account B GET Account A /renewals denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_b_sess.get "#{base_a}/expansion_signals", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Account B GET Account A /expansion_signals denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_b_sess.get "#{base_a}/voice_call_logs", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Account B GET Account A /voice_call_logs denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_b_sess.post "#{base_a}/voice_call_logs",
                  params: { direction: 'inbound', consent_recorded: true, duration_seconds: 60, disposition: 'completed', transcript_summary: 'Cross tenant' }.to_json,
                  headers: json_headers(owner_b_csrf)
(assert_eq('Account B POST Account A /voice_call_logs denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
