# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R6 Stage 15.1:
# Agency Client Management, White-Label, Template Marketplace & Developer Ecosystem Backend.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'
require 'digest'

puts '=== DFS RevenueOS R6 Stage 15.1: Agency, White-Label, Marketplace & Developer Ecosystem Verification ==='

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
    email: "s151_#{tag}_#{suffix}@example.test",
    username: "s151_#{tag}_#{suffix}",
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

# 1. Setup synthetic accounts & workspaces
owner_a = create_test_user!('owner_a')
member_a = create_test_user!('member_a')
owner_b = create_test_user!('owner_b')
suffix = SecureRandom.hex(3)

account_a = RevenueOS::CustomerAccount.create!(slug: "s151-acct-a-#{suffix}", name: 'Stage 15 Agency A', owner: owner_a, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: owner_a, role: 'owner', status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_a, user: member_a, role: 'member', status: 'active')

account_b = RevenueOS::CustomerAccount.create!(slug: "s151-acct-b-#{suffix}", name: 'Stage 15 Client B', owner: owner_b, status: 'active')
RevenueOS::AccountMembership.create!(customer_account: account_b, user: owner_b, role: 'owner', status: 'active')

biz_a1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s151-ws-a1-#{suffix}", name: 'Agency HQ').business
biz_a2 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: account_a, key: "s151-ws-a2-#{suffix}", name: 'Managed Sub-Brand').business
LeadIntelligence::Membership.create!(user: member_a, business: biz_a1, role: 'member')
biz_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: account_b, key: "s151-ws-b-#{suffix}", name: 'External Tenant B').business

# 2. Model & Security Constraint Checks
puts "\n--- 1. Model, XSS & SSRF Constraint Checks ---"
self_link = RevenueOS::Ecosystem::AgencyClientLink.new(
  customer_account: account_a, agency_business: biz_a1,
  client_customer_account: account_a, client_business: biz_a1,
  created_by_user: owner_a
)
(assert_eq('Reject agency_business_id == client_business_id', self_link.valid?, false) ? passed += 1 : failed += 1)

bad_hex = RevenueOS::Ecosystem::WhiteLabelProfile.new(
  customer_account: account_a, brand_name: 'Bad Hex', primary_color_hex: 'gold', accent_color_hex: '#111111'
)
(assert_eq('Reject non-hex primary_color_hex', bad_hex.valid?, false) ? passed += 1 : failed += 1)

xss_logo = RevenueOS::Ecosystem::WhiteLabelProfile.new(
  customer_account: account_a, brand_name: 'XSS Logo', logo_url: 'javascript:alert(1)'
)
(assert_eq('Reject javascript: logo_url', xss_logo.valid?, false) ? passed += 1 : failed += 1)

http_logo = RevenueOS::Ecosystem::WhiteLabelProfile.new(
  customer_account: account_a, brand_name: 'HTTP Logo', logo_url: 'http://cdn.example.com/logo.png'
)
(assert_eq('Reject non-HTTPS logo_url', http_logo.valid?, false) ? passed += 1 : failed += 1)

neg_install = RevenueOS::Ecosystem::MarketplaceTemplate.new(
  customer_account: account_a, business: biz_a1, created_by_user: owner_a,
  slug: 'bad-installs', title: 'Bad', category: 'brain_playbook', install_count: -1
)
(assert_eq('Reject negative install_count on MarketplaceTemplate', neg_install.valid?, false) ? passed += 1 : failed += 1)

ssrf_urls = [
  'http://hooks.example.com/event',
  'https://localhost/hook',
  'https://127.0.0.1/hook',
  'https://169.254.169.254/latest/meta-data',
  'https://10.0.0.1/internal',
  'https://192.168.1.1/admin',
  'https://[::1]/loopback'
]
ssrf_all_rejected = ssrf_urls.all? do |bad_url|
  ep = RevenueOS::Ecosystem::WebhookEndpoint.new(
    customer_account: account_a, business: biz_a1, created_by_user: owner_a,
    url: bad_url, signing_secret_prefix: 'test_prefix_1234',
    signing_secret_digest: Digest::SHA256.hexdigest('dummy'), events: ['deal.won']
  )
  !ep.valid?
end
(assert_true('WebhookEndpoint rejects HTTP, localhost, loopback, link-local & RFC1918 SSRF URLs', ssrf_all_rejected) ? passed += 1 : failed += 1)

# 3. API Auth & Unauthenticated Check
puts "\n--- 2. Unauthenticated & White-Label Profile Checks ---"
acct_a_base = "/api/v1/revenue_os/accounts/#{account_a.slug}"
ws_a1_base = "#{acct_a_base}/workspaces/#{biz_a1.key}"
ws_b_base = "/api/v1/revenue_os/accounts/#{account_b.slug}/workspaces/#{biz_b.key}"

anon = ActionDispatch::Integration::Session.new(Rails.application)
anon.host! 'localhost'
anon.get "#{acct_a_base}/white_label_profile", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unauthenticated GET /white_label_profile returns 401', anon.response.status, 401) ? passed += 1 : failed += 1)
(assert_true('Unauthenticated response sets Cache-Control: no-store', anon.response.headers['Cache-Control'].to_s.include?('no-store')) ? passed += 1 : failed += 1)

owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
member_sess, member_csrf = sign_in_session(member_a)
owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

# Member denied PATCH white_label_profile
member_sess.patch "#{acct_a_base}/white_label_profile",
                  params: { brand_name: 'Member Hack' }.to_json,
                  headers: json_headers(member_csrf)
(assert_eq('Member PATCH /white_label_profile denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

# Owner updates white_label_profile
owner_a_sess.patch "#{acct_a_base}/white_label_profile",
                   params: {
                     brand_name: 'DevForge Executive OS',
                     custom_domain: "os-#{suffix}.devforge.example",
                     primary_color_hex: '#D4AF37',
                     accent_color_hex: '#0B0B0C',
                     logo_url: 'https://cdn.devforge.example/logo.svg',
                     support_email: 'support@devforge.example',
                     powered_by_visible: false
                   }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Owner PATCH /white_label_profile returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ecosystem.white_label_updated recorded', RevenueOS::AuditEvent.where(action: 'ecosystem.white_label_updated', customer_account: account_a).exists?) ? passed += 1 : failed += 1)

member_sess.get "#{acct_a_base}/white_label_profile", headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Member GET /white_label_profile returns 200', member_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('White-label brand_name persisted', JSON.parse(member_sess.response.body).dig('white_label_profile', 'brand_name'), 'DevForge Executive OS') ? passed += 1 : failed += 1)

# 4. Agency Client Links
puts "\n--- 3. Agency Client Link Authorization & Revocation Checks ---"
owner_a_sess.post "#{ws_a1_base}/agency_clients",
                  params: { client_business_id: biz_a2.id, access_scope: 'managed' }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Dual-admin same-account agency link returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
link_id = JSON.parse(owner_a_sess.response.body).dig('agency_client', 'id')
(assert_true('AuditEvent ecosystem.agency_client_linked recorded', RevenueOS::AuditEvent.where(action: 'ecosystem.agency_client_linked', target_id: link_id).exists?) ? passed += 1 : failed += 1)

# Cross-account attach without client-account admin fails closed with 403
owner_a_sess.post "#{ws_a1_base}/agency_clients",
                  params: { client_business_id: biz_b.id, access_scope: 'read_only' }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Cross-account agency link without client-account admin denied with 403', owner_a_sess.response.status, 403) ? passed += 1 : failed += 1)

# Revoke and double-revoke
owner_a_sess.post "#{ws_a1_base}/agency_clients/#{link_id}/revoke", headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /agency_clients/:id/revoke returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ecosystem.agency_client_revoked recorded', RevenueOS::AuditEvent.where(action: 'ecosystem.agency_client_revoked', target_id: link_id).exists?) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/agency_clients/#{link_id}/revoke", headers: json_headers(owner_a_csrf)
(assert_eq('Double revoke on agency client link blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# 5. Template Marketplace
puts "\n--- 4. Marketplace Template Visibility, Publishing & Install Checks ---"
member_sess.post "#{ws_a1_base}/marketplace_templates",
                 params: { slug: 'member-deny', title: 'Deny', category: 'brain_playbook' }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /marketplace_templates denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/marketplace_templates",
                  params: {
                    slug: "ph-real-estate-playbook-#{suffix}",
                    title: 'Port Harcourt Real Estate Playbook',
                    category: 'brain_playbook',
                    visibility: 'marketplace',
                    description: 'Reusable real-estate Brain blueprint.',
                    payload: { stages: %w[discovery proposal won], score_threshold: 75 }
                  }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /marketplace_templates (draft) returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
tpl_id = JSON.parse(owner_a_sess.response.body).dig('marketplace_template', 'id')

# Draft template hidden from Account B
owner_b_sess.get "#{ws_b_base}/marketplace_templates", headers: { 'HTTP_ACCEPT' => 'application/json' }
b_tpl_ids_before = JSON.parse(owner_b_sess.response.body)['marketplace_templates'].map { |t| t['id'] }
(assert_eq('Draft marketplace template is hidden from Account B', b_tpl_ids_before.include?(tpl_id), false) ? passed += 1 : failed += 1)

# Publish template
owner_a_sess.post "#{ws_a1_base}/marketplace_templates/#{tpl_id}/publish", headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /marketplace_templates/:id/publish returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_true('AuditEvent ecosystem.template_published recorded', RevenueOS::AuditEvent.where(action: 'ecosystem.template_published', target_id: tpl_id).exists?) ? passed += 1 : failed += 1)

# Double publish blocked
owner_a_sess.post "#{ws_a1_base}/marketplace_templates/#{tpl_id}/publish", headers: json_headers(owner_a_csrf)
(assert_eq('Double publish blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# Account B sees published marketplace template and can install it
owner_b_sess.get "#{ws_b_base}/marketplace_templates", headers: { 'HTTP_ACCEPT' => 'application/json' }
b_tpl_ids_after = JSON.parse(owner_b_sess.response.body)['marketplace_templates'].map { |t| t['id'] }
(assert_eq('Published marketplace template visible to Account B', b_tpl_ids_after.include?(tpl_id), true) ? passed += 1 : failed += 1)

owner_b_sess.post "#{ws_b_base}/marketplace_templates/#{tpl_id}/install", headers: json_headers(owner_b_csrf)
(assert_eq('Account B owner installs published marketplace template (200)', owner_b_sess.response.status, 200) ? passed += 1 : failed += 1)
install_body = JSON.parse(owner_b_sess.response.body)
(assert_eq('Template install_count incremented to 1', install_body.dig('marketplace_template', 'install_count'), 1) ? passed += 1 : failed += 1)
(assert_eq('Installed blueprint payload returned', install_body.dig('installed_blueprint', 'score_threshold'), 75) ? passed += 1 : failed += 1)

# 6. Scoped API Keys & ApiKeyAuthenticator
puts "\n--- 5. Scoped API Keys & Digest Authentication Checks ---"
member_sess.post "#{ws_a1_base}/api_keys",
                 params: { name: 'Member Key', scopes: ['metrics:read'] }.to_json,
                 headers: json_headers(member_csrf)
(assert_eq('Member POST /api_keys denied with 403', member_sess.response.status, 403) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/api_keys",
                  params: { name: 'BI Read Key', scopes: %w[metrics:read opportunities:read] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /api_keys returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
key_res = JSON.parse(owner_a_sess.response.body)
api_key_id = key_res.dig('api_key', 'id')
raw_key = key_res['plaintext_key']
(assert_true('POST /api_keys returns plaintext_key once with dfs_ros_ prefix', raw_key.to_s.start_with?('dfs_ros_')) ? passed += 1 : failed += 1)

# GET /api_keys omits plaintext_key and token_digest
owner_a_sess.get "#{ws_a1_base}/api_keys", headers: { 'HTTP_ACCEPT' => 'application/json' }
listed_key = JSON.parse(owner_a_sess.response.body)['api_keys'].find { |k| k['id'] == api_key_id }
(assert_true('GET /api_keys omits plaintext_key and token_digest', !listed_key.key?('plaintext_key') && !listed_key.key?('token_digest')) ? passed += 1 : failed += 1)

# AuditEvent metadata excludes raw key & digest
key_audit = RevenueOS::AuditEvent.find_by(action: 'ecosystem.api_key_issued', target_id: api_key_id)
(assert_true('AuditEvent ecosystem.api_key_issued excludes raw key & digest', key_audit.present? && !key_audit.metadata.to_json.include?(raw_key) && !key_audit.metadata.to_json.include?(Digest::SHA256.hexdigest(raw_key))) ? passed += 1 : failed += 1)

# ApiKeyAuthenticator checks
authed = RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate(raw_key)
(assert_eq('ApiKeyAuthenticator accepts valid key', authed&.id, api_key_id) ? passed += 1 : failed += 1)
(assert_eq('ApiKeyAuthenticator rejects tampered key', RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate("#{raw_key}x"), nil) ? passed += 1 : failed += 1)

# Revoke API key -> authenticator rejects & double revoke returns 422
owner_a_sess.post "#{ws_a1_base}/api_keys/#{api_key_id}/revoke", headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /api_keys/:id/revoke returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)
(assert_eq('ApiKeyAuthenticator rejects revoked key', RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate(raw_key), nil) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/api_keys/#{api_key_id}/revoke", headers: json_headers(owner_a_csrf)
(assert_eq('Double revoke on API key blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# Expired key check
expired_res = RevenueOS::Ecosystem::ApiKeyService.issue!(
  actor: owner_a, account: account_a, business: biz_a1,
  name: 'Expired Key', scopes: ['metrics:read'], expires_at: 5.minutes.ago
)
(assert_eq('ApiKeyAuthenticator rejects expired key', RevenueOS::Ecosystem::ApiKeyAuthenticator.authenticate(expired_res[:plaintext_key]), nil) ? passed += 1 : failed += 1)

# 7. Webhook Endpoints
puts "\n--- 6. Webhook Endpoint Registry & SSRF/Status Checks ---"
owner_a_sess.post "#{ws_a1_base}/webhook_endpoints",
                  params: { url: 'https://169.254.169.254/latest/meta-data', events: ['deal.won'] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('POST /webhook_endpoints rejects SSRF metadata URL with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

owner_a_sess.post "#{ws_a1_base}/webhook_endpoints",
                  params: { url: 'https://hooks.devforge.example/revenue-os', events: %w[deal.won opportunity.qualified] }.to_json,
                  headers: json_headers(owner_a_csrf)
(assert_eq('Owner POST /webhook_endpoints (HTTPS) returns 201', owner_a_sess.response.status, 201) ? passed += 1 : failed += 1)
wh_res = JSON.parse(owner_a_sess.response.body)
wh_id = wh_res.dig('webhook_endpoint', 'id')
(assert_true('POST /webhook_endpoints returns signing_secret once with whsec_dfs_ prefix', wh_res['signing_secret'].to_s.start_with?('whsec_dfs_')) ? passed += 1 : failed += 1)

owner_a_sess.get "#{ws_a1_base}/webhook_endpoints", headers: { 'HTTP_ACCEPT' => 'application/json' }
listed_wh = JSON.parse(owner_a_sess.response.body)['webhook_endpoints'].find { |e| e['id'] == wh_id }
(assert_true('GET /webhook_endpoints omits signing_secret and signing_secret_digest', !listed_wh.key?('signing_secret') && !listed_wh.key?('signing_secret_digest')) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{ws_a1_base}/webhook_endpoints/#{wh_id}/status",
                   params: { status: 'paused' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Webhook status active -> paused returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{ws_a1_base}/webhook_endpoints/#{wh_id}/status",
                   params: { status: 'revoked' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Webhook status paused -> revoked returns 200', owner_a_sess.response.status, 200) ? passed += 1 : failed += 1)

owner_a_sess.patch "#{ws_a1_base}/webhook_endpoints/#{wh_id}/status",
                   params: { status: 'active' }.to_json,
                   headers: json_headers(owner_a_csrf)
(assert_eq('Mutating revoked webhook endpoint blocked with 422', owner_a_sess.response.status, 422) ? passed += 1 : failed += 1)

# 8. Cross-Tenant Isolation (Account B owner denied all Account A endpoints)
puts "\n--- 7. Cross-Tenant Isolation Checks ---"
[
  "#{acct_a_base}/white_label_profile",
  "#{ws_a1_base}/agency_clients",
  "#{ws_a1_base}/marketplace_templates",
  "#{ws_a1_base}/api_keys",
  "#{ws_a1_base}/webhook_endpoints"
].each do |path|
  owner_b_sess.get path, headers: { 'HTTP_ACCEPT' => 'application/json' }
  (assert_eq("Account B GET #{path.split('/').last} on Account A denied with 403", owner_b_sess.response.status, 403) ? passed += 1 : failed += 1)
end

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
