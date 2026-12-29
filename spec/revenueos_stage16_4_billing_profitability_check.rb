# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R7 Stage 16.4 (Track B):
# Billing Adapter Contract, Invoices, Signed Webhook Reconciliation & ProfitabilityGuard.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'
require 'openssl'

puts '=== DFS RevenueOS R7 Stage 16.4: Billing Adapter, Signed Webhooks & ProfitabilityGuard Verification ==='

PASSWORD = 'StrongTestPassword!2026'
WEBHOOK_SECRET = "mock_billing_secret_#{SecureRandom.hex(16)}"
orig_wh_secret = ENV['MOCK_BILLING_WEBHOOK_SECRET']
orig_allow_mock = ENV['REVENUEOS_ALLOW_MOCK_BILLING']
ENV['MOCK_BILLING_WEBHOOK_SECRET'] = WEBHOOK_SECRET
ENV['REVENUEOS_ALLOW_MOCK_BILLING'] = 'true'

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
    email: "s164_#{tag}_#{suffix}@example.test",
    username: "s164_#{tag}_#{suffix}",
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

def sign_webhook(raw_body)
  OpenSSL::HMAC.hexdigest('sha256', WEBHOOK_SECRET, raw_body.b)
end

begin
  # 1. Setup synthetic accounts, users, and suspended subscription invariant
  owner_a = create_test_user!('owner_a')
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  suffix = SecureRandom.hex(3)

  account_a = RevenueOS::CustomerAccount.create!(slug: "s164-acct-a-#{suffix}", name: 'Stage 16.4 Account A', owner: owner_a, status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

  account_b = RevenueOS::CustomerAccount.create!(slug: "s164-acct-b-#{suffix}", name: 'Stage 16.4 Account B', owner: owner_b, status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

  # Suspended subscription on Account A to prove payment webhook NEVER lifts security suspension
  plan = RevenueOS::SubscriptionPlan.create!(code: "s164_plan_#{suffix}", name: 'S164 Plan', active: true)
  pv = RevenueOS::PlanVersion.create!(
    subscription_plan: plan, version_number: 1, currency: 'NGN',
    monthly_price_minor: 10_000_000, business_limit: 3, feature_keys: [], published: true
  )
  suspended_sub = RevenueOS::AccountSubscription.create!(
    customer_account: account_a, plan_version: pv,
    billing_cycle: 'monthly', status: 'suspended', starts_at: Time.current
  )

  # 2. Model & Constraint Checks
  puts "\n--- 1. Model, PG Constraint & Metadata Scrubbing Checks ---"
  bad_total_inv = RevenueOS::Billing::Invoice.new(
    customer_account: account_a, invoice_number: "BAD-#{suffix}", currency: 'NGN',
    subtotal_minor: 10_000, tax_minor: 500, total_minor: 99_999
  )
  (assert_eq('Reject Invoice where total_minor != subtotal_minor + tax_minor', bad_total_inv.valid?, false) ? passed += 1 : failed += 1)

  valid_inv_tmp = RevenueOS::Billing::Invoice.create!(
    customer_account: account_a, invoice_number: "SCRUB-#{suffix}", currency: 'NGN',
    subtotal_minor: 500_000, tax_minor: 0, total_minor: 500_000, status: 'issued', issued_at: Time.current
  )
  bad_amt_attempt = RevenueOS::Billing::PaymentAttempt.new(
    customer_account: account_a, invoice: valid_inv_tmp, provider: 'mock_hosted',
    provider_reference: "zero_#{suffix}", idempotency_key: "zero_#{suffix}",
    amount_minor: 0, initiated_at: Time.current
  )
  (assert_eq('Reject PaymentAttempt with amount_minor <= 0', bad_amt_attempt.valid?, false) ? passed += 1 : failed += 1)

  scrub_attempt = RevenueOS::Billing::PaymentAttempt.create!(
    customer_account: account_a, invoice: valid_inv_tmp, provider: 'mock_hosted',
    provider_reference: "scrub_#{suffix}", idempotency_key: "scrub_#{suffix}",
    amount_minor: 500_000, initiated_at: Time.current,
    metadata: { safe: 'ok', pan: '4111111111111111', nested: { cvv: '123', pin: '0000', otp: '999999', note: 'keep' } }
  )
  (assert_true('PaymentAttempt recursively scrubs pan/cvv/pin/otp from metadata',
               scrub_attempt.metadata['safe'] == 'ok' && !scrub_attempt.metadata.to_json.include?('4111111111111111') && !scrub_attempt.metadata.to_json.include?('cvv')) ? passed += 1 : failed += 1)

  unverified_ev = RevenueOS::Billing::PaymentWebhookEvent.new(
    customer_account: account_a, invoice: valid_inv_tmp, payment_attempt: scrub_attempt,
    provider: 'mock_hosted', event_id: "unv_#{suffix}", event_type: 'payment.succeeded',
    payload_sha256: Digest::SHA256.hexdigest('{}'), signature_verified: false, outcome: 'reconciled', created_at: Time.current
  )
  (assert_eq('Reject PaymentWebhookEvent with signature_verified: false', unverified_ev.valid?, false) ? passed += 1 : failed += 1)

  # 3. API Auth & Invoice Lifecycle
  puts "\n--- 2. Unauthenticated, Invoice Lifecycle & Member Auth Checks ---"
  acct_a_base = "/api/v1/revenue_os/accounts/#{account_a.slug}"

  anon = ActionDispatch::Integration::Session.new(Rails.application)
  anon.host! 'localhost'
  anon.get "#{acct_a_base}/invoices", headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('Unauthenticated GET /invoices returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
  (assert_true('Unauthenticated response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, _owner_b_csrf = sign_in_session(owner_b)

  member_a_sess.post "#{acct_a_base}/invoices",
                     params: { invoice_number: "MEM-#{suffix}", line_items: [{ description: 'Test', quantity: 1, unit_price_minor: 100_000 }] }.to_json,
                     headers: json_headers(member_a_csrf)
  (assert_eq('Member POST /invoices denied with 403', member_a_sess.response.status, 403) ? passed += 1 : failed += 1)

  # Owner creates draft invoice (NGN 100,000.00 = 10_000_000 minor + 750_000 tax = 10_750_000)
  owner_a_sess.post "#{acct_a_base}/invoices",
                    params: {
                      invoice_number: "INV-2026-#{suffix}",
                      account_subscription_id: suspended_sub.id,
                      line_items: [{ description: 'RevenueOS Pro Plan', quantity: 1, unit_price_minor: 10_000_000 }],
                      tax_minor: 750_000
                    }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('Owner POST /invoices returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
  inv_body = JSON.parse(owner_a_sess.response.body)['invoice']
  inv_id = inv_body['id']
  (assert_eq('Draft invoice total_minor == 10_750_000', inv_body['total_minor'], 10_750_000) ? passed += 1 : failed += 1)

  # Issue invoice & block double-issue
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/issue", headers: json_headers(owner_a_csrf)
  (assert_eq('POST /invoices/:id/issue returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/issue", headers: json_headers(owner_a_csrf)
  (assert_eq('Double-issue on issued invoice blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

  # Create & void a separate draft invoice
  owner_a_sess.post "#{acct_a_base}/invoices",
                    params: { invoice_number: "VOID-#{suffix}", line_items: [{ description: 'Cancel me', quantity: 1, unit_price_minor: 100_000 }] }.to_json,
                    headers: json_headers(owner_a_csrf)
  void_inv_id = JSON.parse(owner_a_sess.response.body).dig('invoice', 'id')
  owner_a_sess.post "#{acct_a_base}/invoices/#{void_inv_id}/void", headers: json_headers(owner_a_csrf)
  (assert_eq('POST /invoices/:id/void on draft returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

  # 4. Hosted Checkout, Prohibited Card Data & Unactivated Live Providers
  puts "\n--- 3. Hosted Checkout, Raw Card Blocking & Provider Guards ---"
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/checkout",
                    params: { idempotency_key: "card-reject-#{suffix}", card_number: '4111111111111111', cvv: '123' }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('Checkout rejects raw card_number/cvv with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/checkout",
                    params: { idempotency_key: "ps-reject-#{suffix}", provider: 'paystack' }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('Unactivated paystack checkout fails closed with 503', owner_a_sess.response.status, 503) ? passed += 1 : failed += 1)

  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/checkout",
                    params: { idempotency_key: "fw-reject-#{suffix}", provider: 'flutterwave' }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('Unactivated flutterwave checkout fails closed with 503', owner_a_sess.response.status, 503) ? passed += 1 : failed += 1)

  checkout_key = "mock-co-#{suffix}"
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/checkout",
                    params: { idempotency_key: checkout_key, provider: 'mock_hosted' }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('mock_hosted checkout returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
  att_body = JSON.parse(owner_a_sess.response.body)['payment_attempt']
  provider_ref = att_body['provider_reference']
  (assert_true('Sandbox checkout_url returned', att_body['checkout_url'].to_s.start_with?('https://checkout.sandbox.revenueos.invalid/mock/')) ? passed += 1 : failed += 1)

  # Idempotent replay returns same PaymentAttempt
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/checkout",
                    params: { idempotency_key: checkout_key, provider: 'mock_hosted' }.to_json,
                    headers: json_headers(owner_a_csrf)
  (assert_eq('Idempotent checkout replay returns identical PaymentAttempt', JSON.parse(owner_a_sess.response.body).dig('payment_attempt', 'id'), att_body['id']) ? passed += 1 : failed += 1)

  # 5. Signed Webhook Reconciliation & Replay Idempotency
  puts "\n--- 4. Signed Webhook Reconciliation, Size Limit & Zero Double-Credit ---"
  wh_sess = ActionDispatch::Integration::Session.new(Rails.application)
  wh_sess.host! 'localhost'

  # > 64 KB rejected with 413
  oversized_body = { pad: 'x' * 70_000 }.to_json
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
               params: oversized_body,
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => sign_webhook(oversized_body) }
  (assert_eq('Webhook > 64 KB rejected with 413', wh_sess.response.status, 413) ? passed += 1 : failed += 1)

  # Unactivated paystack webhook rejected with 503
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/paystack',
               params: '{}',
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => 'abc' }
  (assert_eq('Unactivated paystack webhook fails closed with 503', wh_sess.response.status, 503) ? passed += 1 : failed += 1)

  # Invalid signature rejected with 401
  good_payload = {
    event_id: "evt_#{suffix}",
    event_type: 'payment.succeeded',
    provider_reference: provider_ref,
    amount_minor: 10_750_000,
    currency: 'NGN'
  }.to_json
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
               params: good_payload,
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => 'deadbeef' }
  (assert_eq('Invalid HMAC signature rejected with 401', wh_sess.response.status, 401) ? passed += 1 : failed += 1)

  # Amount mismatch rejected with 422
  mismatch_payload = {
    event_id: "evt_badamt_#{suffix}",
    event_type: 'payment.succeeded',
    provider_reference: provider_ref,
    amount_minor: 1_000,
    currency: 'NGN'
  }.to_json
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
               params: mismatch_payload,
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => sign_webhook(mismatch_payload) }
  (assert_eq('Amount mismatch webhook rejected with 422', wh_sess.response.status, 422) ? passed += 1 : failed += 1)

  # Valid signed payment.succeeded reconciles invoice, attempt & immutable Ledger
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
               params: good_payload,
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => sign_webhook(good_payload) }
  (assert_eq('Valid signed payment.succeeded webhook returns 200', wh_sess.response.status, 200) ? passed += 1 : failed += 1)
  (assert_eq('Invoice transitioned to paid', RevenueOS::Billing::Invoice.find(inv_id).status, 'paid') ? passed += 1 : failed += 1)
  (assert_eq('Finance::Ledger balance credited with 10_750_000', RevenueOS::Finance::Ledger.balance_minor(account: account_a, currency: 'NGN'), 10_750_000) ? passed += 1 : failed += 1)
  (assert_eq('Security suspension on AccountSubscription NOT lifted by payment', suspended_sub.reload.status, 'suspended') ? passed += 1 : failed += 1)
  (assert_true('AuditEvent billing.payment_reconciled recorded', RevenueOS::AuditEvent.where(action: 'billing.payment_reconciled', customer_account: account_a, target_id: inv_id).exists?) ? passed += 1 : failed += 1)

  # Duplicate replay returns 200 { duplicate: true } with ZERO double-credit
  wh_sess.post '/api/v1/revenue_os/webhooks/payments/mock_hosted',
               params: good_payload,
               headers: { 'CONTENT_TYPE' => 'application/json', 'X-Billing-Signature' => sign_webhook(good_payload) }
  (assert_eq('Duplicate webhook replay returns 200', wh_sess.response.status, 200) ? passed += 1 : failed += 1)
  (assert_eq('Duplicate webhook response has duplicate: true', JSON.parse(wh_sess.response.body)['duplicate'], true) ? passed += 1 : failed += 1)
  (assert_eq('Zero double-credit after duplicate webhook replay', RevenueOS::Finance::Ledger.balance_minor(account: account_a, currency: 'NGN'), 10_750_000) ? passed += 1 : failed += 1)

  # Voiding a paid invoice blocked (422)
  owner_a_sess.post "#{acct_a_base}/invoices/#{inv_id}/void", headers: json_headers(owner_a_csrf)
  (assert_eq('Voiding a paid invoice blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

  # Append-only immutability on PaymentWebhookEvent
  ev_rec = RevenueOS::Billing::PaymentWebhookEvent.find_by!(event_id: "evt_#{suffix}")
  ev_ro = false
  begin
    ev_rec.destroy!
  rescue ActiveRecord::ReadOnlyRecord
    ev_ro = true
  end
  (assert_true('PaymentWebhookEvent is append-only (destroy! raises ReadOnlyRecord)', ev_ro) ? passed += 1 : failed += 1)

  # 6. ReconciliationRun & ProfitabilityGuard
  puts "\n--- 5. ReconciliationRun & ProfitabilityGuard Checks ---"
  owner_a_sess.post "#{acct_a_base}/profitability/reconcile", headers: json_headers(owner_a_csrf)
  (assert_eq('POST /profitability/reconcile returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
  rec_body = JSON.parse(owner_a_sess.response.body)['reconciliation_run']
  (assert_eq('Balanced account reconciliation status == matched & discrepancy == 0', [rec_body['status'], rec_body['discrepancy_minor']], ['matched', 0]) ? passed += 1 : failed += 1)

  # Healthy profitability check (revenue 10_750_000, cost 0 -> healthy)
  period_key = Time.current.utc.strftime('%Y-%m')
  owner_a_sess.get "#{acct_a_base}/profitability?period_key=#{period_key}", headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('GET /profitability returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
  (assert_eq('Healthy margin policy_status == healthy', JSON.parse(owner_a_sess.response.body).dig('profitability', 'policy_status'), 'healthy') ? passed += 1 : failed += 1)

  # Warning margin check (post 9_000_000 debit -> profit 1_750_000, margin 1627 bps < 2000 bps -> warning)
  RevenueOS::Finance::Ledger.post!(
    account: account_a, entry_type: 'credit_debit', amount_minor: -9_000_000,
    currency: 'NGN', idempotency_key: "s164-cost-warn-#{suffix}"
  )
  warn_snap = RevenueOS::Billing::ProfitabilityGuard.evaluate!(account: account_a, period_key: period_key)
  (assert_eq('Low margin (<2000 bps) sets policy_status == warning', warn_snap.policy_status, 'warning') ? passed += 1 : failed += 1)

  # ensure_spend_allowed! raises ProfitabilityThrottleError when pushing profit negative
  throttled_err = false
  begin
    RevenueOS::Billing::ProfitabilityGuard.ensure_spend_allowed!(account: account_a, period_key: period_key, proposed_cost_minor: 2_000_000)
  rescue RevenueOS::Billing::ProfitabilityGuard::ProfitabilityThrottleError
    throttled_err = true
  end
  (assert_true('ProfitabilityGuard.ensure_spend_allowed! blocks spend pushing gross profit negative', throttled_err) ? passed += 1 : failed += 1)

  # Negative profit -> throttled
  RevenueOS::Finance::Ledger.post!(
    account: account_a, entry_type: 'credit_debit', amount_minor: -3_000_000,
    currency: 'NGN', idempotency_key: "s164-cost-neg-#{suffix}"
  )
  neg_snap = RevenueOS::Billing::ProfitabilityGuard.evaluate!(account: account_a, period_key: period_key)
  (assert_eq('Negative gross profit sets policy_status == throttled', neg_snap.policy_status, 'throttled') ? passed += 1 : failed += 1)

  # Discrepancy detection: create an uncredited paid invoice directly
  RevenueOS::Billing::Invoice.create!(
    customer_account: account_a, invoice_number: "DISC-#{suffix}", currency: 'NGN',
    subtotal_minor: 250_000, tax_minor: 0, total_minor: 250_000, status: 'paid', paid_at: Time.current
  )
  disc_run = RevenueOS::Billing::ReconciliationService.run!(actor: owner_a, account: account_a)
  (assert_eq('ReconciliationRun detects discrepancy (discrepancy_minor == 250_000)', [disc_run.status, disc_run.discrepancy_minor], ['discrepancy_detected', 250_000]) ? passed += 1 : failed += 1)

  # 7. Cross-Tenant Isolation (Account B denied Account A billing endpoints)
  puts "\n--- 6. Cross-Tenant Isolation Checks ---"
  owner_b_sess.get "#{acct_a_base}/invoices", headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('Account B GET Account A /invoices denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

  owner_b_sess.get "#{acct_a_base}/profitability", headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq('Account B GET Account A /profitability denied with 403', owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)

  puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
  abort("#{failed} check(s) failed") if failed > 0
ensure
  if orig_wh_secret.nil?
    ENV.delete('MOCK_BILLING_WEBHOOK_SECRET')
  else
    ENV['MOCK_BILLING_WEBHOOK_SECRET'] = orig_wh_secret
  end
  if orig_allow_mock.nil?
    ENV.delete('REVENUEOS_ALLOW_MOCK_BILLING')
  else
    ENV['REVENUEOS_ALLOW_MOCK_BILLING'] = orig_allow_mock
  end
end
