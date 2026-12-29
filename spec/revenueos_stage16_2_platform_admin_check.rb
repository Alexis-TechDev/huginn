# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R7 Stage 16.2:
# Isolated Platform Admin (/platform_admin/*), Mandatory TOTP MFA & Unaudited switch_to_user Removal.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

puts '=== DFS RevenueOS R7 Stage 16.2: Isolated Platform Admin & TOTP MFA Verification ==='

PASSWORD = 'StrongTestPassword!2026'
orig_mfa_key = ENV['PLATFORM_ADMIN_MFA_KEY']
ENV['PLATFORM_ADMIN_MFA_KEY'] = SecureRandom.hex(32) if ENV['PLATFORM_ADMIN_MFA_KEY'].to_s.strip.empty?
passed = 0
failed = 0

begin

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

def create_test_user!(tag, admin: false)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s162_#{tag}_#{suffix}@example.test",
    username: "s162_#{tag}_#{suffix}",
    password: PASSWORD,
    password_confirmation: PASSWORD,
    admin: admin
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

# 1. Verify switch_to_user removal
puts "\n--- 1. Unaudited switch_to_user Removal Checks ---"
(assert_eq('Admin::UsersController does NOT define switch_to_user', Admin::UsersController.instance_methods(false).include?(:switch_to_user), false) ? passed += 1 : failed += 1)

route_missing = false
begin
  Rails.application.routes.recognize_path('/admin/users/1/switch_to_user', method: :post)
rescue ActionController::RoutingError
  route_missing = true
end
(assert_true('POST /admin/users/1/switch_to_user route is not recognized', route_missing) ? passed += 1 : failed += 1)

# 2. Setup users, roles, and customer accounts
flat_admin = create_test_user!('flat_admin', admin: true)
super_admin = create_test_user!('super_admin', admin: false)
support_admin = create_test_user!('support_admin', admin: false)
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')
suffix = SecureRandom.hex(3)

# Bootstrap initial super_admin and support_admin role records
super_role = RevenueOS::PlatformAdmin::Role.create!(user: super_admin, role: 'super_admin', status: 'active')
RevenueOS::PlatformAdmin::Role.create!(user: support_admin, role: 'support_admin', status: 'active', granted_by_user: super_admin)

account_a = RevenueOS::CustomerAccount.create!(slug: "s162-acct-a-#{suffix}", name: 'Stage 16.2 Account A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s162-acct-b-#{suffix}", name: 'Stage 16.2 Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

# 3. Unauthenticated & Strict Headers + Flat User#admin? Denial
puts "\n--- 2. Unauthenticated, Security Headers & Flat User#admin? Denial ---"
anon = ActionDispatch::Integration::Session.new(Rails.application)
anon.host! 'localhost'
anon.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /platform_admin/roles returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('Response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)
(assert_true("Response sets strict CSP default-src 'none'", anon.response.headers['Content-Security-Policy'].to_s.include?("default-src 'none'")) ? passed += 1 : failed += 1)
(assert_eq('Response sets X-Content-Type-Options: nosniff', anon.response.headers['X-Content-Type-Options'], 'nosniff') ? passed += 1 : failed += 1)
(assert_eq('Response sets Referrer-Policy: no-referrer', anon.response.headers['Referrer-Policy'], 'no-referrer') ? passed += 1 : failed += 1)

flat_sess, _flat_csrf = sign_in_session(flat_admin)
flat_sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Flat User#admin? (no PlatformAdmin::Role) denied /platform_admin/roles with 403', flat_sess.response.status, 403) ? passed += 1 : failed += 1)

# 4. Mandatory MFA Step-Up Lifecycle (Enroll, Sealed DB, Replay, Lockout, Recovery, Stale Step-Up)
puts "\n--- 3. Mandatory TOTP MFA & Step-Up Lifecycle Checks ---"
super_sess, super_csrf = sign_in_session(super_admin)

super_sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Role holder without MFA step-up blocked from /platform_admin/roles (403)', super_sess.response.status, 403) ? passed += 1 : failed += 1)
(assert_eq('Error code is mfa_step_up_required', JSON.parse(super_sess.response.body)['error'], 'mfa_step_up_required') ? passed += 1 : failed += 1)

super_sess.post '/platform_admin/mfa/enroll', headers: json_headers(super_csrf)
(assert_eq('POST /platform_admin/mfa/enroll returns 201', super_sess.response.status, 201) ? passed += 1 : failed += 1)
enroll_body = JSON.parse(super_sess.response.body)['mfa']
totp_secret = enroll_body['totp_secret']
recovery_codes = enroll_body['recovery_codes']
(assert_true('Enroll returns totp_secret, otpauth_uri, and 8 recovery_codes', totp_secret.present? && enroll_body['otpauth_uri'].to_s.start_with?('otpauth://totp/') && recovery_codes.is_a?(Array) && recovery_codes.size == 8) ? passed += 1 : failed += 1)

cred = RevenueOS::PlatformAdmin::MfaCredential.find_by!(user_id: super_admin.id)
(assert_true('DB stores AES-GCM sealed secret (no plaintext secret or recovery codes)', !cred.encrypted_totp_secret.include?(totp_secret) && !cred.recovery_code_digests.to_json.include?(recovery_codes.first)) ? passed += 1 : failed += 1)

# Verify with valid TOTP code
valid_code = RevenueOS::PlatformAdmin::TotpService.code_for(totp_secret)
super_sess.post '/platform_admin/mfa/verify', params: { code: valid_code }.to_json, headers: json_headers(super_csrf)
(assert_eq('POST /platform_admin/mfa/verify with valid TOTP returns 200', super_sess.response.status, 200) ? passed += 1 : failed += 1)
super_csrf = JSON.parse(super_sess.response.body).dig('mfa', 'csrf_token') || super_csrf

# Re-enroll while enabled blocked (422)
super_sess.post '/platform_admin/mfa/enroll', headers: json_headers(super_csrf)
(assert_eq('Re-enrolling while MFA already enabled blocked with 422', super_sess.response.status, 422) ? passed += 1 : failed += 1)

# Replay of the SAME TOTP timestep fails (401)
super_sess.post '/platform_admin/mfa/verify', params: { code: valid_code }.to_json, headers: json_headers(super_csrf)
(assert_eq('Replaying same TOTP timestep fails with 401', super_sess.response.status, 401) ? passed += 1 : failed += 1)

# Recovery code works once then fails on reuse
first_recovery = recovery_codes.first
super_sess.post '/platform_admin/mfa/verify', params: { recovery_code: first_recovery }.to_json, headers: json_headers(super_csrf)
(assert_eq('One-time recovery code verifies (200)', super_sess.response.status, 200) ? passed += 1 : failed += 1)
super_csrf = JSON.parse(super_sess.response.body).dig('mfa', 'csrf_token') || super_csrf

super_sess.post '/platform_admin/mfa/verify', params: { recovery_code: first_recovery }.to_json, headers: json_headers(super_csrf)
(assert_eq('Reusing consumed recovery code fails (401)', super_sess.response.status, 401) ? passed += 1 : failed += 1)

# Test 5 consecutive wrong codes lock credential (429) on support_admin
support_sess, support_csrf = sign_in_session(support_admin)
support_sess.post '/platform_admin/mfa/enroll', headers: json_headers(support_csrf)
support_secret = JSON.parse(support_sess.response.body).dig('mfa', 'totp_secret')
5.times do
  support_sess.post '/platform_admin/mfa/verify', params: { code: '000000' }.to_json, headers: json_headers(support_csrf)
end
support_sess.post '/platform_admin/mfa/verify', params: { code: RevenueOS::PlatformAdmin::TotpService.code_for(support_secret) }.to_json, headers: json_headers(support_csrf)
(assert_eq('6th attempt after 5 failures returns 429 Locked', support_sess.response.status, 429) ? passed += 1 : failed += 1)

# Unlock support_admin credential in test DB and complete valid step-up
RevenueOS::PlatformAdmin::MfaCredential.find_by!(user_id: support_admin.id).update!(failed_attempts: 0, locked_until: nil)
support_sess.post '/platform_admin/mfa/verify', params: { code: RevenueOS::PlatformAdmin::TotpService.code_for(support_secret) }.to_json, headers: json_headers(support_csrf)
(assert_eq('Support admin MFA step-up succeeds (200)', support_sess.response.status, 200) ? passed += 1 : failed += 1)
support_csrf = JSON.parse(support_sess.response.body).dig('mfa', 'csrf_token') || support_csrf

# Stale step-up (> 15 minutes) rejected (403 mfa_step_up_required)
require 'active_support/testing/time_helpers'
time_helper = Object.new.extend(ActiveSupport::Testing::TimeHelpers)
time_helper.travel(16.minutes) do
  super_sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('Stale MFA step-up (> 15 minutes) rejected with 403', super_sess.response.status, 403) ? passed += 1 : failed += 1)
  (assert_eq('Stale MFA step-up returns mfa_step_up_required', JSON.parse(super_sess.response.body)['error'], 'mfa_step_up_required') ? passed += 1 : failed += 1)
end

# 5. Role Governance
puts "\n--- 4. Platform Admin Role Governance Checks ---"
support_sess.post '/platform_admin/roles', params: { user_id: owner_b.id, role: 'finance_admin' }.to_json, headers: json_headers(support_csrf)
(assert_eq('support_admin denied POST /platform_admin/roles with 403', support_sess.response.status, 403) ? passed += 1 : failed += 1)

super_sess.post '/platform_admin/roles', params: { user_id: owner_b.id, role: 'finance_admin' }.to_json, headers: json_headers(super_csrf)
(assert_eq('super_admin grants finance_admin role (201)', super_sess.response.status, 201) ? passed += 1 : failed += 1)
granted_role_id = JSON.parse(super_sess.response.body).dig('role', 'id')

super_sess.post "/platform_admin/roles/#{granted_role_id}/revoke", headers: json_headers(super_csrf)
(assert_eq('super_admin revokes finance_admin role (200)', super_sess.response.status, 200) ? passed += 1 : failed += 1)

# Self-revoking the last active super_admin blocked (422)
super_sess.post "/platform_admin/roles/#{super_role.id}/revoke", headers: json_headers(super_csrf)
(assert_eq('Revoking last active super_admin blocked with 422', super_sess.response.status, 422) ? passed += 1 : failed += 1)

# 6. SupportAccessSession Consent & Emergency Break-Glass
puts "\n--- 5. SupportAccessSession Consent & Break-Glass Checks ---"
support_sess.post '/platform_admin/support_sessions',
                  params: {
                    account_slug: account_a.slug,
                    target_user_id: owner_a.id,
                    access_mode: 'customer_consented',
                    reason: 'Investigating billing summary display',
                    ttl_minutes: 30
                  }.to_json,
                  headers: json_headers(support_csrf)
(assert_eq('Create customer_consented support session returns 201', support_sess.response.status, 201) ? passed += 1 : failed += 1)
consented_body = JSON.parse(support_sess.response.body)['support_session']
consented_id = consented_body['id']
(assert_eq('customer_consented session starts pending (not active)', consented_body['status'], 'pending') ? passed += 1 : failed += 1)

owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
member_a_sess, member_a_csrf = sign_in_session(member_a)
owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

# Account B user & Account A member denied approving
owner_b_sess.post "/api/v1/revenue_os/accounts/#{account_a.slug}/support_access_sessions/#{consented_id}/approve", headers: json_headers(owner_b_csrf)
(assert_eq('Account B user denied approving Account A support session (403)', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

member_a_sess.post "/api/v1/revenue_os/accounts/#{account_a.slug}/support_access_sessions/#{consented_id}/approve", headers: json_headers(member_a_csrf)
(assert_eq('Customer member denied approving support session (403)', member_a_sess.response.status, 403) ? passed += 1 : failed += 1)

# Account A owner approves -> active
owner_a_sess.post "/api/v1/revenue_os/accounts/#{account_a.slug}/support_access_sessions/#{consented_id}/approve", headers: json_headers(owner_a_csrf)
(assert_eq('Account A owner approves support session (200)', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('Approved session status is active', JSON.parse(owner_a_sess.response.body).dig('support_access_session', 'status'), 'active') ? passed += 1 : failed += 1)

# Emergency break-glass with short reason (< 20 chars) rejected (422)
support_sess.post '/platform_admin/support_sessions',
                  params: {
                    account_slug: account_a.slug,
                    target_user_id: owner_a.id,
                    access_mode: 'emergency_break_glass',
                    reason: 'too short',
                    ttl_minutes: 30
                  }.to_json,
                  headers: json_headers(support_csrf)
(assert_eq('Break-glass with <20 char reason rejected with 422', support_sess.response.status, 422) ? passed += 1 : failed += 1)

# TTL > 60 minutes rejected (422)
support_sess.post '/platform_admin/support_sessions',
                  params: {
                    account_slug: account_a.slug,
                    target_user_id: owner_a.id,
                    access_mode: 'emergency_break_glass',
                    reason: 'Incident #401: Urgent tenant lock diagnosis requested by on-call',
                    ttl_minutes: 90
                  }.to_json,
                  headers: json_headers(support_csrf)
(assert_eq('Support session TTL > 60 minutes rejected with 422', support_sess.response.status, 422) ? passed += 1 : failed += 1)

# Valid break-glass creates active session & dual audit trails
support_sess.post '/platform_admin/support_sessions',
                  params: {
                    account_slug: account_a.slug,
                    target_user_id: owner_a.id,
                    access_mode: 'emergency_break_glass',
                    reason: 'Incident #401: Urgent tenant lock diagnosis requested by on-call',
                    ttl_minutes: 45
                  }.to_json,
                  headers: json_headers(support_csrf)
(assert_eq('Valid emergency_break_glass returns 201', support_sess.response.status, 201) ? passed += 1 : failed += 1)
bg_body = JSON.parse(support_sess.response.body)['support_session']
bg_id = bg_body['id']
(assert_eq('Break-glass session starts active', bg_body['status'], 'active') ? passed += 1 : failed += 1)
(assert_true('Break-glass logged to both PlatformAdmin::AuditEntry and customer AuditEvent',
             RevenueOS::PlatformAdmin::AuditEntry.where(event_type: 'support_access.emergency_started', target_id: bg_id).exists? &&
             RevenueOS::AuditEvent.where(action: 'support_access.emergency_started', customer_account: account_a, target_id: bg_id).exists?) ? passed += 1 : failed += 1)

# Revoke and double-revoke
support_sess.post "/platform_admin/support_sessions/#{bg_id}/revoke", headers: json_headers(support_csrf)
(assert_eq('Revoke support session returns 200', support_sess.response.status, 200) ? passed += 1 : failed += 1)
support_sess.post "/platform_admin/support_sessions/#{bg_id}/revoke", headers: json_headers(support_csrf)
(assert_eq('Double revoke on support session blocked with 422', support_sess.response.status, 422) ? passed += 1 : failed += 1)

# 7. AuditEntry Immutability & Secret Hygiene
puts "\n--- 6. AuditEntry Immutability & Secret Hygiene Checks ---"
audit_sample = RevenueOS::PlatformAdmin::AuditEntry.last
upd_blocked = false
del_blocked = false
begin
  audit_sample.update!(event_type: 'tampered')
rescue ActiveRecord::ReadOnlyRecord
  upd_blocked = true
end
begin
  audit_sample.destroy!
rescue ActiveRecord::ReadOnlyRecord
  del_blocked = true
end
(assert_true('PlatformAdmin::AuditEntry blocks update! and destroy! with ReadOnlyRecord', upd_blocked && del_blocked) ? passed += 1 : failed += 1)

all_pa_audit_json = RevenueOS::PlatformAdmin::AuditEntry.pluck(:metadata).to_json
leaked_secret = all_pa_audit_json.include?(totp_secret) ||
                all_pa_audit_json.include?(cred.encrypted_totp_secret) ||
                recovery_codes.any? { |rc| all_pa_audit_json.include?(rc) }
(assert_eq('Zero plaintext TOTP secrets, encrypted blobs, or recovery codes in audit metadata', leaked_secret, false) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
ensure
  if orig_mfa_key.nil?
    ENV.delete('PLATFORM_ADMIN_MFA_KEY')
  else
    ENV['PLATFORM_ADMIN_MFA_KEY'] = orig_mfa_key
  end
end
