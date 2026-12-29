# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R7 Stage 16.5 (Track C):
# ADR-01 Shared PG Cache, Global Baseline CSP, ADR-03 PG 18 RLS Proof & ADR-06 Backup Envelope.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'
require 'digest'

puts '=== DFS RevenueOS R7 Stage 16.5 (Track C): Infrastructure & Data Hardening Verification ==='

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
    email: "s165_#{tag}_#{suffix}@example.test",
    username: "s165_#{tag}_#{suffix}",
    password: PASSWORD,
    password_confirmation: PASSWORD
  )
  u.requires_no_invitation_code!
  u.confirmed_at = Time.current if u.respond_to?(:confirmed_at=)
  u.save!
  u
end

suffix = SecureRandom.hex(4)

# ==============================================================================
# 1. ADR-01: Shared Multi-Worker PostgreSQL Cache Store
# ==============================================================================
puts "\n--- 1. ADR-01: Shared PostgreSQL Cache Store ---"
(assert_true('Rails.cache in production is RevenueOS::Infra::PgCacheStore (NOT MemoryStore)',
             Rails.cache.is_a?(RevenueOS::Infra::PgCacheStore) && !Rails.cache.is_a?(ActiveSupport::Cache::MemoryStore)) ? passed += 1 : failed += 1)

store_a = RevenueOS::Infra::PgCacheStore.new
store_b = RevenueOS::Infra::PgCacheStore.new

shared_key = "s165:shared:#{suffix}"
store_a.write(shared_key, { worker: 'puma-1', count: 42 }, expires_in: 60.seconds)
(assert_eq('Independent PgCacheStore instance B reads value written by instance A', store_b.read(shared_key), { worker: 'puma-1', count: 42 }) ? passed += 1 : failed += 1)

counter_key = "s165:rate_limit:#{suffix}"
c1 = store_a.increment(counter_key, 1, expires_in: 60.seconds)
c2 = store_b.increment(counter_key, 1, expires_in: 60.seconds)
c3 = store_a.increment(counter_key, 1, expires_in: 60.seconds)
(assert_eq('Cross-instance atomic increment produces 1 -> 2 -> 3', [c1, c2, c3], [1, 2, 3]) ? passed += 1 : failed += 1)

exp_key = "s165:expired:#{suffix}"
store_a.write(exp_key, 'ephemeral', expires_in: 1.second)
ActiveRecord::Base.connection.exec_query(
  "UPDATE revenue_os_cache_entries SET expires_at = NOW() - INTERVAL '10 seconds' WHERE key = $1",
  'ForceExpire',
  [ActiveRecord::Relation::QueryAttribute.new('key', exp_key, ActiveRecord::Type::String.new)]
)
(assert_eq('Expired cache entry returns nil', store_b.read(exp_key), nil) ? passed += 1 : failed += 1)

reset_val = store_b.increment(exp_key, 1, expires_in: 60.seconds)
(assert_eq('Re-incrementing expired key resets counter to 1', reset_val, 1) ? passed += 1 : failed += 1)

# Prune expired removes expired rows without touching live rows
prune_key = "s165:prune:#{suffix}"
store_a.write(prune_key, 'stale', expires_in: 1.second)
ActiveRecord::Base.connection.exec_query(
  "UPDATE revenue_os_cache_entries SET expires_at = NOW() - INTERVAL '10 seconds' WHERE key = $1",
  'ForceExpirePrune',
  [ActiveRecord::Relation::QueryAttribute.new('key', prune_key, ActiveRecord::Type::String.new)]
)
pruned_count = store_a.prune_expired!
(assert_true('prune_expired! deletes expired row and preserves live shared_key', pruned_count >= 1 && store_b.read(shared_key).present?) ? passed += 1 : failed += 1)

# ==============================================================================
# 2. Global Baseline CSP (without downgrading stricter controllers)
# ==============================================================================
puts "\n--- 2. Global Baseline CSP & Controller Precedence ---"
sess = ActionDispatch::Integration::Session.new(Rails.application)
sess.host! 'localhost'

sess.get '/users/sign_in'
sign_in_csp = sess.response.headers['Content-Security-Policy'].to_s
(assert_eq('GET /users/sign_in returns 200 OK', sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_true('GET /users/sign_in emits enforced global baseline CSP directives',
             sign_in_csp.include?("base-uri 'self'") &&
             sign_in_csp.include?("object-src 'none'") &&
             sign_in_csp.include?("frame-ancestors 'none'") &&
             sign_in_csp.include?("form-action 'self'")) ? passed += 1 : failed += 1)

sess.get '/api/v1/revenue_os/accounts', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /api/v1/revenue_os/accounts returns 401', sess.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('GET /api/v1/revenue_os/accounts emits enforced Content-Security-Policy', sess.response.headers['Content-Security-Policy'].to_s.include?("frame-ancestors 'none'")) ? passed += 1 : failed += 1)

sess.get '/platform_admin/roles', headers: { 'HTTP_ACCEPT' => 'application/json' }
pa_csp = sess.response.headers['Content-Security-Policy'].to_s
(assert_eq('Unauthenticated GET /platform_admin/roles returns 401', sess.response.status, 401) ? passed += 1 : failed += 1)
(assert_true("GET /platform_admin/roles retains stricter default-src 'none' enforced CSP",
             pa_csp.include?("default-src 'none'") && sess.response.headers['Content-Security-Policy-Report-Only'].nil?) ? passed += 1 : failed += 1)

# ==============================================================================
# 3. ADR-03: TenantRlsContext & PostgreSQL 18 Engine-Level Non-Superuser RLS Proof
# ==============================================================================
puts "\n--- 3. ADR-03: TenantRlsContext & PG 18 Engine-Level RLS Proof ---"
owner_a = create_test_user!('owner_a')
owner_b = create_test_user!('owner_b')
acct_a = RevenueOS::CustomerAccount.create!(slug: "s165-a-#{suffix}", name: 'RLS Account A', owner: owner_a, status: 'active')
acct_b = RevenueOS::CustomerAccount.create!(slug: "s165-b-#{suffix}", name: 'RLS Account B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')
biz_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, key: "s165-ws-a-#{suffix}", name: 'RLS WS A').business
biz_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, key: "s165-ws-b-#{suffix}", name: 'RLS WS B').business

inside_id = nil
RevenueOS::Infra::TenantRlsContext.with_account(acct_a) do |id|
  inside_id = RevenueOS::Infra::TenantRlsContext.current_account_id
  raise 'ID mismatch' unless inside_id == id
end
outside_id = RevenueOS::Infra::TenantRlsContext.current_account_id
(assert_eq('TenantRlsContext sets transaction-local GUC inside block', inside_id, acct_a.id) ? passed += 1 : failed += 1)
(assert_eq('TenantRlsContext clears GUC after transaction exits', outside_id, nil) ? passed += 1 : failed += 1)

# Seed one row per tenant across all 4 core tenant tables
RevenueOS::Discovery::Opportunity.create!(customer_account: acct_a, business: biz_a, created_by_user: owner_a, source_channel: 'manual', title: 'Opp A', signal_text: 'A', score_total: 50)
RevenueOS::Discovery::Opportunity.create!(customer_account: acct_b, business: biz_b, created_by_user: owner_b, source_channel: 'manual', title: 'Opp B', signal_text: 'B', score_total: 50)
RevenueOS::Sales::Deal.create!(customer_account: acct_a, business: biz_a, owner_user: owner_a, title: 'Deal A', stage: 'discovery', currency: 'NGN', value_minor: 100_000)
RevenueOS::Sales::Deal.create!(customer_account: acct_b, business: biz_b, owner_user: owner_b, title: 'Deal B', stage: 'discovery', currency: 'NGN', value_minor: 100_000)
RevenueOS::Billing::Invoice.create!(customer_account: acct_a, invoice_number: "RLS-A-#{suffix}", currency: 'NGN', subtotal_minor: 100_000, tax_minor: 0, total_minor: 100_000)
RevenueOS::Billing::Invoice.create!(customer_account: acct_b, invoice_number: "RLS-B-#{suffix}", currency: 'NGN', subtotal_minor: 100_000, tax_minor: 0, total_minor: 100_000)
RevenueOS::Finance::Ledger.post!(account: acct_a, entry_type: 'credit_grant', amount_minor: 100_000, currency: 'NGN', idempotency_key: "rls-a-#{suffix}")
RevenueOS::Finance::Ledger.post!(account: acct_b, entry_type: 'credit_grant', amount_minor: 100_000, currency: 'NGN', idempotency_key: "rls-b-#{suffix}")

rls_tables = %w[revenue_os_opportunities revenue_os_deals revenue_os_invoices financial_ledger_entries]
conn = ActiveRecord::Base.connection
begin
  conn.execute("DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'revenueos_rls_probe') THEN CREATE ROLE revenueos_rls_probe NOSUPERUSER NOBYPASSRLS NOLOGIN; END IF; END $$;")
  conn.execute('GRANT USAGE ON SCHEMA public TO revenueos_rls_probe')
  conn.execute('GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA public TO revenueos_rls_probe')
  conn.execute('GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO revenueos_rls_probe')

  rls_tables.each do |tbl|
    conn.execute("ALTER TABLE #{tbl} ENABLE ROW LEVEL SECURITY")
    conn.execute("ALTER TABLE #{tbl} FORCE ROW LEVEL SECURITY")
    conn.execute("DROP POLICY IF EXISTS rls_probe_tenant_isolation ON #{tbl}")
    conn.execute(<<~SQL)
      CREATE POLICY rls_probe_tenant_isolation ON #{tbl}
      USING (customer_account_id = nullif(current_setting('app.current_account_id', true), '')::bigint)
      WITH CHECK (customer_account_id = nullif(current_setting('app.current_account_id', true), '')::bigint)
    SQL
  end

  # Verify under non-superuser role
  no_ctx_zero = true
  acct_a_only = true
  acct_b_zero_a = true
  cross_insert_blocked = false

  ActiveRecord::Base.transaction(requires_new: true) do
    conn.execute('SET LOCAL ROLE revenueos_rls_probe')
    rls_tables.each do |tbl|
      cnt = conn.select_value("SELECT COUNT(*) FROM #{tbl}").to_i
      no_ctx_zero &&= (cnt == 0)
    end
  end

  RevenueOS::Infra::TenantRlsContext.with_account(acct_a) do
    conn.execute('SET LOCAL ROLE revenueos_rls_probe')
    rls_tables.each do |tbl|
      ids = conn.select_values("SELECT DISTINCT customer_account_id FROM #{tbl}").map(&:to_i)
      acct_a_only &&= (ids == [acct_a.id])
    end

    begin
      conn.execute(<<~SQL)
        INSERT INTO revenue_os_invoices
          (customer_account_id, invoice_number, currency, subtotal_minor, tax_minor, total_minor, line_items, status, created_at, updated_at)
        VALUES
          (#{acct_b.id}, 'CROSS-#{suffix}', 'NGN', 1000, 0, 1000, '[]'::jsonb, 'draft', NOW(), NOW())
      SQL
    rescue ActiveRecord::StatementInvalid => e
      cross_insert_blocked = e.message.include?('row-level security') || e.cause.is_a?(PG::InsufficientPrivilege)
    end
  end

  RevenueOS::Infra::TenantRlsContext.with_account(acct_b) do
    conn.execute('SET LOCAL ROLE revenueos_rls_probe')
    rls_tables.each do |tbl|
      a_rows = conn.select_value("SELECT COUNT(*) FROM #{tbl} WHERE customer_account_id = #{acct_a.id}").to_i
      acct_b_zero_a &&= (a_rows == 0)
    end
  end

  (assert_true('PG 18 RLS: no-context non-superuser session sees 0 rows across all 4 tables', no_ctx_zero) ? passed += 1 : failed += 1)
  (assert_true('PG 18 RLS: Account A context sees ONLY Account A rows across all 4 tables', acct_a_only) ? passed += 1 : failed += 1)
  (assert_true('PG 18 RLS: Account B context sees 0 Account A rows across all 4 tables', acct_b_zero_a) ? passed += 1 : failed += 1)
  (assert_true('PG 18 RLS: Account A INSERT of Account B row fails with PG RLS violation (42501)', cross_insert_blocked) ? passed += 1 : failed += 1)
ensure
  rls_tables.each do |tbl|
    conn.execute("DROP POLICY IF EXISTS rls_probe_tenant_isolation ON #{tbl}")
    conn.execute("ALTER TABLE #{tbl} NO FORCE ROW LEVEL SECURITY")
    conn.execute("ALTER TABLE #{tbl} DISABLE ROW LEVEL SECURITY")
  end
end

# ==============================================================================
# 4. ADR-06: Portable Backup Key Escrow Envelope (PBKDF2 + AES-256-GCM)
# ==============================================================================
puts "\n--- 4. ADR-06: Portable BackupEnvelope Verification ---"
short_rejected = false
begin
  RevenueOS::Infra::BackupEnvelope.encrypt(plaintext_bytes: 'test', passphrase: 'too-short')
rescue RevenueOS::Infra::BackupEnvelope::InvalidPassphraseError
  short_rejected = true
end
(assert_true('BackupEnvelope rejects passphrase < 16 chars', short_rejected) ? passed += 1 : failed += 1)

passphrase = "RevenueOS-Portable-Escrow-#{SecureRandom.hex(8)}"
sample_bin = "\x00\x01\x02DFS RevenueOS Backup Payload #{suffix}\xFF\xFE".b
envelope = RevenueOS::Infra::BackupEnvelope.encrypt(
  plaintext_bytes: sample_bin,
  passphrase: passphrase,
  metadata: { db: 'dfs1b_checks', stage: '16.5' }
)
(assert_true('Envelope JSON never contains passphrase', !envelope.include?(passphrase)) ? passed += 1 : failed += 1)

decrypted = RevenueOS::Infra::BackupEnvelope.decrypt(envelope_json: envelope, passphrase: passphrase)
(assert_eq('BackupEnvelope round-trips binary payload identically', decrypted[:plaintext_bytes], sample_bin) ? passed += 1 : failed += 1)

# Wrong passphrase rejected
wrong_pw = false
begin
  RevenueOS::Infra::BackupEnvelope.decrypt(envelope_json: envelope, passphrase: 'WrongPassphrase!2026999')
rescue RevenueOS::Infra::BackupEnvelope::DecryptionError
  wrong_pw = true
end
(assert_true('BackupEnvelope rejects wrong passphrase', wrong_pw) ? passed += 1 : failed += 1)

# Flipped ciphertext byte rejected
parsed_env = JSON.parse(envelope)
ct_bytes = Base64.strict_decode64(parsed_env['ciphertext']).bytes
ct_bytes[0] ^= 0xFF
tampered_ct = JSON.generate(parsed_env.merge('ciphertext' => Base64.strict_encode64(ct_bytes.pack('C*'))))
ct_rejected = false
begin
  RevenueOS::Infra::BackupEnvelope.decrypt(envelope_json: tampered_ct, passphrase: passphrase)
rescue RevenueOS::Infra::BackupEnvelope::DecryptionError
  ct_rejected = true
end
(assert_true('BackupEnvelope rejects flipped ciphertext byte', ct_rejected) ? passed += 1 : failed += 1)

# Flipped auth tag byte rejected
tag_bytes = Base64.strict_decode64(parsed_env['auth_tag']).bytes
tag_bytes[0] ^= 0xFF
tampered_tag = JSON.generate(parsed_env.merge('auth_tag' => Base64.strict_encode64(tag_bytes.pack('C*'))))
tag_rejected = false
begin
  RevenueOS::Infra::BackupEnvelope.decrypt(envelope_json: tampered_tag, passphrase: passphrase)
rescue RevenueOS::Infra::BackupEnvelope::DecryptionError
  tag_rejected = true
end
(assert_true('BackupEnvelope rejects flipped auth_tag byte', tag_rejected) ? passed += 1 : failed += 1)

# Tampered metadata/AAD rejected
tampered_meta = JSON.generate(parsed_env.merge('metadata' => { 'db' => 'tampered', 'stage' => '16.5' }))
meta_rejected = false
begin
  RevenueOS::Infra::BackupEnvelope.decrypt(envelope_json: tampered_meta, passphrase: passphrase)
rescue RevenueOS::Infra::BackupEnvelope::DecryptionError
  meta_rejected = true
end
(assert_true('BackupEnvelope rejects tampered metadata/AAD', meta_rejected) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
