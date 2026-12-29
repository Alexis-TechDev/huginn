# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 2.3:
# Append-only platform_audit_events + versioned /api/v1/revenue_os/* JSON API.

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

def expect_error(error_class)
  yield
  false
rescue error_class
  true
end

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s23_#{tag}_#{suffix}@example.test",
    username: "s23_#{tag}_#{suffix}",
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
  unless sess.response.status == 302 || sess.response.status == 303
    raise "Expected sign_in redirect, got #{sess.response.status}"
  end

  sess.get '/workspace'
  post_csrf = extract_csrf(sess.response.body)
  raise 'Failed to extract authenticated CSRF token' unless post_csrf

  [sess, post_csrf]
end

created_users = []
created_accounts = []
created_businesses = []

begin
  owner_a = create_test_user!('owner_a')
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  invitee = create_test_user!('invitee')
  created_users.concat([owner_a, member_a, owner_b, invitee])

  acct_a = RevenueOS::CustomerAccount.create!(name: 'API Alpha Corp', slug: "api-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'API Beta Corp', slug: "api-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta HQ', key: "beta-hq-#{SecureRandom.hex(3)}").business
  created_businesses << ws_b
  inv_b = RevenueOS::InvitationService.invite!(actor: owner_b, account: acct_b, email: 'other@example.test')[:invitation]

  # 1. Unauthenticated requests fail closed with 401 JSON and Cache-Control: no-store
  r = run_check('Unauthenticated API requests fail closed with 401 JSON and Cache-Control: no-store') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'

    anon.get '/api/v1/revenue_os/accounts'
    s1 = anon.response.status
    cc1 = anon.response.headers['Cache-Control']
    ct1 = anon.response.media_type

    anon.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces"
    s2 = anon.response.status

    s1 == 401 && cc1.to_s.include?('no-store') && ct1 == 'application/json' && s2 == 401
  end
  r == 1 ? passed += 1 : failed += 1

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  invitee_sess, invitee_csrf = sign_in_session(invitee)

  # 2. Owner lists accounts, provisions workspace (201), invites user (201), and revokes a second invite (200) with audit events
  created_ws_key = "alpha-api-#{SecureRandom.hex(3)}"
  invite_raw_token = nil
  r = run_check('Owner API flow: list accounts, provision workspace (201), invite (201), revoke (200), and audit log hygiene') do
    owner_a_sess.get '/api/v1/revenue_os/accounts', headers: { 'Accept' => 'application/json' }
    acct_list = JSON.parse(owner_a_sess.response.body)
    listed_ok = owner_a_sess.response.status == 200 &&
                acct_list['accounts'].map { |a| a['slug'] } == [acct_a.slug] &&
                owner_a_sess.response.headers['Cache-Control'].to_s.include?('no-store')

    owner_a_sess.post "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces",
      params: { name: 'Alpha API Workspace', key: created_ws_key, category: 'operations' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    ws_body = JSON.parse(owner_a_sess.response.body)
    ws_ok = owner_a_sess.response.status == 201 && ws_body.dig('workspace', 'key') == created_ws_key
    created_ws = LeadIntelligence::Business.find_by!(key: created_ws_key)
    created_businesses << created_ws

    owner_a_sess.post "/api/v1/revenue_os/accounts/#{acct_a.slug}/invitations",
      params: { email: invitee.email, account_role: 'member', business_key: created_ws_key, workspace_role: 'admin' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    inv_body = JSON.parse(owner_a_sess.response.body)
    inv_ok = owner_a_sess.response.status == 201 && inv_body['raw_token'].present?
    invite_raw_token = inv_body['raw_token']

    # Second invite to test DELETE revoke
    owner_a_sess.post "/api/v1/revenue_os/accounts/#{acct_a.slug}/invitations",
      params: { email: 'revoke_me@example.test', account_role: 'member' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    rev_target_id = JSON.parse(owner_a_sess.response.body).dig('invitation', 'id')

    owner_a_sess.delete "/api/v1/revenue_os/accounts/#{acct_a.slug}/invitations/#{rev_target_id}",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    rev_body = JSON.parse(owner_a_sess.response.body)
    rev_ok = owner_a_sess.response.status == 200 && rev_body.dig('invitation', 'status') == 'revoked'

    audits = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id).to_a
    actions = audits.map(&:action)
    no_token_leaked = audits.none? { |ev| ev.metadata.to_json.include?(invite_raw_token) }

    listed_ok && ws_ok && inv_ok && rev_ok &&
      actions.include?('workspace.created') &&
      actions.include?('invitation.created') &&
      actions.include?('invitation.revoked') &&
      no_token_leaked
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Invitee accepts invitation via API (200), records audit event, and lists account/workspace
  r = run_check('Invitee accepts invitation via API (200), records invitation.accepted audit, and accesses workspace') do
    invitee_sess.post '/api/v1/revenue_os/invitations/accept',
      params: { raw_token: invite_raw_token }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => invitee_csrf }
    accept_body = JSON.parse(invitee_sess.response.body)
    accept_ok = invitee_sess.response.status == 200 &&
                accept_body.dig('invitation', 'status') == 'accepted' &&
                accept_body.dig('business_membership', 'role') == 'admin'

    invitee_sess.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces",
      headers: { 'Accept' => 'application/json' }
    ws_list = JSON.parse(invitee_sess.response.body)
    list_ok = invitee_sess.response.status == 200 &&
              ws_list['workspaces'].map { |w| w['key'] } == [created_ws_key]

    accepted_audit = RevenueOS::AuditEvent.where(
      customer_account_id: acct_a.id,
      actor_user_id: invitee.id,
      action: 'invitation.accepted'
    ).exists?

    accept_ok && list_ok && accepted_audit
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Negative cross-tenant & role authorization checks
  r = run_check('Negative API authorization: cross-tenant access (403/404) and member mutations (403) denied') do
    # Owner A cannot list or create workspaces in Account B
    owner_a_sess.get "/api/v1/revenue_os/accounts/#{acct_b.slug}/workspaces",
      headers: { 'Accept' => 'application/json' }
    cross_list_denied = owner_a_sess.response.status == 403

    owner_a_sess.post "/api/v1/revenue_os/accounts/#{acct_b.slug}/workspaces",
      params: { name: 'Hijack', key: 'hijack-ws' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    cross_create_denied = owner_a_sess.response.status == 403

    # Owner A cannot revoke Account B's invitation via Account A's URL
    owner_a_sess.delete "/api/v1/revenue_os/accounts/#{acct_a.slug}/invitations/#{inv_b.id}",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    cross_revoke_denied = owner_a_sess.response.status == 404

    # Account member cannot provision workspaces or send invites
    member_a_sess.post "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces",
      params: { name: 'Member WS', key: 'member-ws' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_ws_denied = member_a_sess.response.status == 403

    member_a_sess.post "/api/v1/revenue_os/accounts/#{acct_a.slug}/invitations",
      params: { email: 'member_inv@example.test', account_role: 'member' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_inv_denied = member_a_sess.response.status == 403

    cross_list_denied && cross_create_denied && cross_revoke_denied && member_ws_denied && member_inv_denied
  end
  r == 1 ? passed += 1 : failed += 1

  # 5. AuditEvent immutability and sensitive metadata stripping
  r = run_check('RevenueOS::AuditEvent enforces append-only immutability and strips sensitive metadata keys') do
    ev = RevenueOS::AuditEvent.record!(
      action: 'security.test_redaction',
      actor: owner_a,
      account: acct_a,
      metadata: {
        safe_key: 'visible',
        token: 'should-not-persist',
        raw_token: 'raw-should-not-persist',
        password: 'pw-should-not-persist',
        secret: 'sec-should-not-persist',
        nested: { api_secret: 'hidden', ok: true }
      }
    )

    update_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { ev.update!(action: 'tampered') }
    destroy_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { ev.destroy! }
    ev.reload

    stripped_ok = ev.metadata['safe_key'] == 'visible' &&
                  ev.metadata.dig('nested', 'ok') == true &&
                  !ev.metadata.key?('token') &&
                  !ev.metadata.key?('raw_token') &&
                  !ev.metadata.key?('password') &&
                  !ev.metadata.key?('secret') &&
                  !ev.metadata['nested'].key?('api_secret')

    update_blocked && destroy_blocked && stripped_ok
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  RevenueOS::AuditEvent.where(customer_account_id: created_accounts.map(&:id)).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 2.3 verification failed (#{failed} failed)" if failed > 0
