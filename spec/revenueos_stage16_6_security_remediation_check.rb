# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R7 Stage 16.6 (Track D.2):
# Security Remediation & Re-Scan Verification (Session Fixation, SecretBox Fail-Close,
# Mock Billing Production Guard, JSON PgCacheStore Coder & Cache Prune Rake Task).

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'
require 'openssl'
require 'rake'

puts '=== DFS RevenueOS R7 Stage 16.6 (Track D.2): Security Remediation Verification ==='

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
    email: "s166_#{tag}_#{suffix}@example.test",
    username: "s166_#{tag}_#{suffix}",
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

def session_cookie_pair(sess)
  jar = sess.cookies.to_hash
  key = jar.keys.find { |k| k.include?('session') } || jar.keys.first
  [key, jar[key]]
end

def sign_in_session(user)
  sess = ActionDispatch::Integration::Session.new(Rails.application)
  sess.https! if Rails.configuration.force_ssl
  sess.get '/users/sign_in'
  csrf = extract_csrf(sess.response.body)
  sess.post '/users/sign_in', params: {
    authenticity_token: csrf,
    user: { login: user.username, password: PASSWORD }
  }
  raise "Sign-in failed for #{user.username}: status=#{sess.response.status}" unless [200, 302, 303].include?(sess.response.status)

  sess.get '/'
  csrf = extract_csrf(sess.response.body) || csrf
  [sess, csrf]
end

def json_headers(csrf)
  {
    'CONTENT_TYPE' => 'application/json',
    'HTTP_ACCEPT' => 'application/json',
    'HTTP_X_CSRF_TOKEN' => csrf
  }
end

orig_mfa_key = ENV['PLATFORM_ADMIN_MFA_KEY']
orig_allow_mock = ENV['REVENUEOS_ALLOW_MOCK_BILLING']
orig_wh_secret = ENV['MOCK_BILLING_WEBHOOK_SECRET']

begin
  # -------------------------------------------------------------------------
  # 1. Fix #2: SecretBox Production Fail-Close & Key Separation
  # -------------------------------------------------------------------------
  puts "\n--- 1. SecretBox Production Key Separation ---"
  ENV.delete('PLATFORM_ADMIN_MFA_KEY')
  blank_raised = false
  begin
    RevenueOS::PlatformAdmin::SecretBox.seal('totp_test_secret')
  rescue RevenueOS::PlatformAdmin::SecretBox::KeyError
    blank_raised = true
  end
  (assert_true('SecretBox raises KeyError in production when PLATFORM_ADMIN_MFA_KEY is unset', blank_raised) ? passed += 1 : failed += 1)

  ENV['PLATFORM_ADMIN_MFA_KEY'] = 'too-short-key'
  short_raised = false
  begin
    RevenueOS::PlatformAdmin::SecretBox.seal('totp_test_secret')
  rescue RevenueOS::PlatformAdmin::SecretBox::KeyError
    short_raised = true
  end
  (assert_true('SecretBox raises KeyError when PLATFORM_ADMIN_MFA_KEY is < 32 chars', short_raised) ? passed += 1 : failed += 1)

  ENV['PLATFORM_ADMIN_MFA_KEY'] = SecureRandom.hex(32)
  sealed = RevenueOS::PlatformAdmin::SecretBox.seal('totp_test_secret_ok')
  opened = RevenueOS::PlatformAdmin::SecretBox.open(sealed)
  (assert_eq('SecretBox round-trips cleanly with valid 64-char hex PLATFORM_ADMIN_MFA_KEY', opened, 'totp_test_secret_ok') ? passed += 1 : failed += 1)

  # -------------------------------------------------------------------------
  # 2. Fix #1: PlatformAdmin MFA Step-Up Session Fixation Rotation
  # -------------------------------------------------------------------------
  puts "\n--- 2. PlatformAdmin MFA Step-Up Session Rotation ---"
  admin_user = create_test_user!('padmin')
  RevenueOS::PlatformAdmin::Role.create!(user: admin_user, role: 'super_admin', granted_by_user: admin_user)

  sess, pre_csrf = sign_in_session(admin_user)
  cookie_name, pre_cookie_val = session_cookie_pair(sess)
  (assert_true('Pre-MFA session cookie is present', cookie_name.present? && pre_cookie_val.present?) ? passed += 1 : failed += 1)

  sess.post '/platform_admin/mfa/enroll', headers: json_headers(pre_csrf)
  (assert_eq('MFA enroll returns 201', sess.response.status, 201) ? passed += 1 : failed += 1)
  totp_secret = JSON.parse(sess.response.body).dig('mfa', 'totp_secret')
  code = RevenueOS::PlatformAdmin::TotpService.code_for(totp_secret)

  sess.post '/platform_admin/mfa/verify', params: { code: code }.to_json, headers: json_headers(pre_csrf)
  (assert_eq('MFA verify returns 200', sess.response.status, 200) ? passed += 1 : failed += 1)
  verify_body = JSON.parse(sess.response.body)['mfa']
  post_csrf = verify_body['csrf_token']
  _, post_cookie_val = session_cookie_pair(sess)

  (assert_true('MFA verify returns fresh csrf_token different from pre-MFA token', post_csrf.present? && post_csrf != pre_csrf) ? passed += 1 : failed += 1)
  (assert_true('Session cookie value rotated after MFA verify', post_cookie_val.present? && post_cookie_val != pre_cookie_val) ? passed += 1 : failed += 1)

  # Replay the OLD pre-MFA cookie in an isolated session -> must be denied 403
  replay_sess = ActionDispatch::Integration::Session.new(Rails.application)
  replay_sess.https! if Rails.configuration.force_ssl
  replay_sess.cookies[cookie_name] = pre_cookie_val
  replay_sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('Replaying old pre-MFA session cookie to /platform_admin/roles is denied (403)', replay_sess.response.status, 403) ? passed += 1 : failed += 1)

  # New post-MFA session cookie stays signed in and passes step-up (200)
  sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('New post-MFA session cookie accesses /platform_admin/roles (200)', sess.response.status, 200) ? passed += 1 : failed += 1)

  # -------------------------------------------------------------------------
  # 3. Fix #3: Block mock_hosted Billing in Production by Default
  # -------------------------------------------------------------------------
  puts "\n--- 3. Mock Billing Production Fail-Close ---"
  ENV.delete('REVENUEOS_ALLOW_MOCK_BILLING')
  ENV['MOCK_BILLING_WEBHOOK_SECRET'] = "s166_wh_#{SecureRandom.hex(16)}"

  adapter_blocked = false
  begin
    RevenueOS::Billing::PaymentAdapter.for('mock_hosted')
  rescue RevenueOS::Billing::PaymentAdapter::ProviderNotActivatedError
    adapter_blocked = true
  end
  (assert_true('PaymentAdapter.for(mock_hosted) raises ProviderNotActivatedError in production', adapter_blocked) ? passed += 1 : failed += 1)

  owner = create_test_user!('billing_owner')
  suffix = SecureRandom.hex(4)
  account = RevenueOS::CustomerAccount.create!(name: "S166 Corp #{suffix}", slug: "s166-corp-#{suffix}", status: 'active', owner: owner)
  RevenueOS::AccountMembership.create!(customer_account: account, user: owner, role: 'owner', status: 'active')
  invoice = RevenueOS::Billing::Invoice.create!(
    customer_account: account, invoice_number: "S166-INV-#{suffix}", currency: 'NGN',
    subtotal_minor: 500_000, tax_minor: 0, total_minor: 500_000, status: 'issued', issued_at: Time.current
  )

  owner_sess, owner_csrf = sign_in_session(owner)
  owner_sess.post "/api/v1/revenue_os/accounts/#{account.slug}/invoices/#{invoice.id}/checkout",
                  params: { provider: 'mock_hosted', idempotency_key: "s166-chk-blocked-#{suffix}" }.to_json,
                  headers: json_headers(owner_csrf)
  (assert_eq('POST /invoices/:id/checkout with mock_hosted blocked in production (503)', owner_sess.response.status, 503) ? passed += 1 : failed += 1)

  wh_payload = { event_id: "evt_blocked_#{suffix}", event_type: 'payment.succeeded', provider_reference: "mock_ref_#{suffix}", amount_minor: 500_000 }.to_json
  wh_sig = OpenSSL::HMAC.hexdigest('sha256', ENV['MOCK_BILLING_WEBHOOK_SECRET'], wh_payload)
  owner_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
                  params: wh_payload,
                  headers: { 'CONTENT_TYPE' => 'application/json', 'HTTP_X_BILLING_SIGNATURE' => wh_sig }
  (assert_eq('POST /webhooks/payments/mock_hosted blocked in production (503)', owner_sess.response.status, 503) ? passed += 1 : failed += 1)

  # Explicit opt-in enables sandbox mock flow
  ENV['REVENUEOS_ALLOW_MOCK_BILLING'] = 'true'
  owner_sess.post "/api/v1/revenue_os/accounts/#{account.slug}/invoices/#{invoice.id}/checkout",
                  params: { provider: 'mock_hosted', idempotency_key: "s166-chk-ok-#{suffix}" }.to_json,
                  headers: json_headers(owner_csrf)
  (assert_eq('POST /invoices/:id/checkout succeeds (201) when REVENUEOS_ALLOW_MOCK_BILLING=true', owner_sess.response.status, 201) ? passed += 1 : failed += 1)
  pref = JSON.parse(owner_sess.response.body).dig('payment_attempt', 'provider_reference')

  wh_ok_payload = { event_id: "evt_ok_#{suffix}", event_type: 'payment.succeeded', provider_reference: pref, amount_minor: 500_000, currency: 'NGN' }.to_json
  wh_ok_sig = OpenSSL::HMAC.hexdigest('sha256', ENV['MOCK_BILLING_WEBHOOK_SECRET'], wh_ok_payload)
  owner_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
                  params: wh_ok_payload,
                  headers: { 'CONTENT_TYPE' => 'application/json', 'HTTP_X_BILLING_SIGNATURE' => wh_ok_sig }
  (assert_eq('Signed POST /webhooks/payments/mock_hosted succeeds (200) with explicit opt-in', owner_sess.response.status, 200) ? passed += 1 : failed += 1)

  # -------------------------------------------------------------------------
  # 4. Fix #4: JSON-Only PgCacheStore Coder & Prune Rake Task
  # -------------------------------------------------------------------------
  puts "\n--- 4. PgCacheStore JSON Coder & Prune Rake Task ---"
  src_code = File.read(Rails.root.join('app/services/revenue_os/infra/pg_cache_store.rb'))
  (assert_true('pg_cache_store.rb contains zero Marshal.load or Marshal.dump calls', !src_code.include?('Marshal.load') && !src_code.include?('Marshal.dump')) ? passed += 1 : failed += 1)

  store_a = RevenueOS::Infra::PgCacheStore.new
  store_b = RevenueOS::Infra::PgCacheStore.new

  complex_val = {
    'str' => 'hello',
    sym_key: [1, 2.5, true, false, nil, :tag],
    'nested' => { 'ok' => true }
  }
  store_a.write("s166:complex:#{suffix}", complex_val, expires_in: 60.seconds, version: 'v1')
  read_back = store_b.read("s166:complex:#{suffix}", version: 'v1')
  (assert_eq('JSON PgCacheStore round-trips Hash/Array/Symbol/Int/Float/Bool/nil with version', read_back, complex_val) ? passed += 1 : failed += 1)

  stale_ver = store_b.read("s166:complex:#{suffix}", version: 'v2')
  (assert_eq('JSON PgCacheStore respects cache versioning mismatch (returns nil)', stale_ver, nil) ? passed += 1 : failed += 1)

  inc_key = "s166:counter:#{suffix}"
  v1 = store_a.increment(inc_key, 1, expires_in: 30.seconds)
  v2 = store_b.increment(inc_key, 2, expires_in: 30.seconds)
  v3 = store_a.decrement(inc_key, 1, expires_in: 30.seconds)
  (assert_eq('JSON PgCacheStore cross-instance increment/decrement produces [1, 3, 2]', [v1, v2, v3], [1, 3, 2]) ? passed += 1 : failed += 1)

  # Fail-closed on corrupted JSON & unsupported type tag
  conn = ActiveRecord::Base.connection
  corrupt_key = "s166:corrupt:#{suffix}"
  bad_tag_key = "s166:badtag:#{suffix}"
  now = Time.current
  conn.exec_query(
    'INSERT INTO revenue_os_cache_entries (key, value, expires_at, updated_at) VALUES ($1, $2, $3, $4)',
    'Corrupt Seed',
    [
      ActiveRecord::Relation::QueryAttribute.new('key', corrupt_key, ActiveRecord::Type::String.new),
      ActiveRecord::Relation::QueryAttribute.new('value', '{not-valid-json', ActiveRecord::Type::Binary.new),
      ActiveRecord::Relation::QueryAttribute.new('expires_at', now + 60, ActiveRecord::Type::DateTime.new),
      ActiveRecord::Relation::QueryAttribute.new('updated_at', now, ActiveRecord::Type::DateTime.new)
    ]
  )
  conn.exec_query(
    'INSERT INTO revenue_os_cache_entries (key, value, expires_at, updated_at) VALUES ($1, $2, $3, $4)',
    'BadTag Seed',
    [
      ActiveRecord::Relation::QueryAttribute.new('key', bad_tag_key, ActiveRecord::Type::String.new),
      ActiveRecord::Relation::QueryAttribute.new('value', '{"v":1,"val":{"t":"ruby_object","v":"pwn"}}', ActiveRecord::Type::Binary.new),
      ActiveRecord::Relation::QueryAttribute.new('expires_at', now + 60, ActiveRecord::Type::DateTime.new),
      ActiveRecord::Relation::QueryAttribute.new('updated_at', now, ActiveRecord::Type::DateTime.new)
    ]
  )
  (assert_eq('Corrupted JSON cache row fails closed to nil', store_a.read(corrupt_key), nil) ? passed += 1 : failed += 1)
  (assert_eq('Unsupported type tag cache row fails closed to nil', store_a.read(bad_tag_key), nil) ? passed += 1 : failed += 1)

  # Rake task revenue_os:cache:prune
  exp_key = "s166:rake_exp:#{suffix}"
  live_key = "s166:rake_live:#{suffix}"
  store_a.write(exp_key, 'gone', expires_in: 0.05.seconds)
  store_a.write(live_key, 'stays', expires_in: 120.seconds)
  sleep(0.1)

  Rails.application.load_tasks unless Rake::Task.task_defined?('revenue_os:cache:prune')
  Rake::Task['revenue_os:cache:prune'].reenable
  Rake::Task['revenue_os:cache:prune'].invoke

  exp_exists = conn.exec_query('SELECT 1 FROM revenue_os_cache_entries WHERE key = $1', 'Check Exp', [ActiveRecord::Relation::QueryAttribute.new('key', exp_key, ActiveRecord::Type::String.new)]).any?
  live_val = store_b.read(live_key)
  (assert_true('Rake revenue_os:cache:prune deletes expired row and retains live row', !exp_exists && live_val == 'stays') ? passed += 1 : failed += 1)

  puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
  abort("#{failed} check(s) failed") if failed > 0
ensure
  if orig_mfa_key.nil?
    ENV.delete('PLATFORM_ADMIN_MFA_KEY')
  else
    ENV['PLATFORM_ADMIN_MFA_KEY'] = orig_mfa_key
  end
  if orig_allow_mock.nil?
    ENV.delete('REVENUEOS_ALLOW_MOCK_BILLING')
  else
    ENV['REVENUEOS_ALLOW_MOCK_BILLING'] = orig_allow_mock
  end
  if orig_wh_secret.nil?
    ENV.delete('MOCK_BILLING_WEBHOOK_SECRET')
  else
    ENV['MOCK_BILLING_WEBHOOK_SECRET'] = orig_wh_secret
  end
end
