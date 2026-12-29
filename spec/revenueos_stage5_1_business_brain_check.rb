# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R2 Stage 5.1:
# Business Brain Profile, Knowledge Entries, Approved-Only ContextAssembler,
# and tenant-scoped audited /api/v1/revenue_os/.../brain API.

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
    email: "s51_#{tag}_#{suffix}@example.test",
    username: "s51_#{tag}_#{suffix}",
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

created_users = []
created_accounts = []
created_businesses = []

begin
  owner_a = create_test_user!('owner_a')
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  created_users.concat([owner_a, member_a, owner_b])

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Brain Alpha', slug: "s51-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Brain Beta', slug: "s51-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha One', key: "s51-a1-#{SecureRandom.hex(3)}").business
  ws_a2 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Two', key: "s51-a2-#{SecureRandom.hex(3)}").business
  ws_b1 = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta One', key: "s51-b1-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a1, ws_a2, ws_b1])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a1, role: 'member')

  # 1. Model & PostgreSQL check constraints (A0-A5 default A1, categories/statuses, cross-account rejection)
  r = run_check('Brain Profile & Entry enforce A0-A5 default A1, categories/statuses, and cross-account isolation') do
    p_default = RevenueOS::Brain::Profile.create!(customer_account: acct_a, business: ws_a2)
    default_a1 = p_default.ai_autonomy_level == 'A1'

    bad_autonomy = !RevenueOS::Brain::Profile.new(customer_account: acct_a, business: ws_a1, ai_autonomy_level: 'A9').valid?
    cross_acct_profile = !RevenueOS::Brain::Profile.new(customer_account: acct_a, business: ws_b1).valid?
    bad_category = !RevenueOS::Brain::Entry.new(
      business_brain: p_default, customer_account: acct_a, business: ws_a2,
      category: 'invalid_cat', title: 'Bad', content: 'Bad', created_by_user: owner_a
    ).valid?
    cross_ws_entry = !RevenueOS::Brain::Entry.new(
      business_brain: p_default, customer_account: acct_a, business: ws_a1,
      category: 'faq', title: 'Cross WS', content: 'Nope', created_by_user: owner_a
    ).valid?

    conn = ActiveRecord::Base.connection
    pg_autonomy_blocked = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO business_brains (customer_account_id, business_id, ai_autonomy_level, prohibited_claims, created_at, updated_at)
        VALUES (#{acct_b.id}, #{ws_b1.id}, 'A7', '[]'::jsonb, NOW(), NOW())
      SQL
    end

    default_a1 && bad_autonomy && cross_acct_profile && bad_category && cross_ws_entry && pg_autonomy_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. ContextAssembler returns ONLY approved entries and strictly isolates workspaces
  r = run_check('ContextAssembler returns ONLY approved entries and isolates Workspace A2 from Workspace A1 & B1') do
    brain_a2 = RevenueOS::Brain::Profile.find_by!(business_id: ws_a2.id)
    brain_a2.update!(industry: 'Logistics', prohibited_claims: ['Guaranteed instant delivery'])

    e_approved = brain_a2.entries.create!(
      customer_account: acct_a, business: ws_a2, category: 'offer',
      title: 'Approved Offer', content: '48-hour regional freight.',
      status: 'approved', created_by_user: owner_a, approved_by_user: owner_a, approved_at: Time.current
    )
    brain_a2.entries.create!(
      customer_account: acct_a, business: ws_a2, category: 'pricing_rule',
      title: 'Draft Pricing', content: 'Unapproved internal draft.',
      status: 'draft', created_by_user: owner_a
    )
    brain_a2.entries.create!(
      customer_account: acct_a, business: ws_a2, category: 'policy',
      title: 'Archived Policy', content: 'Retired policy.',
      status: 'archived', created_by_user: owner_a
    )

    ctx_a2 = RevenueOS::Brain::ContextAssembler.build(account: acct_a, business: ws_a2)
    ctx_a1 = RevenueOS::Brain::ContextAssembler.build(account: acct_a, business: ws_a1)
    ctx_cross = RevenueOS::Brain::ContextAssembler.build(account: acct_a, business: ws_b1)

    ctx_a2[:approved_entries].map { |e| e[:id] } == [e_approved.id] &&
      ctx_a2[:profile][:industry] == 'Logistics' &&
      ctx_a2[:profile][:prohibited_claims] == ['Guaranteed instant delivery'] &&
      ctx_a1[:approved_entries].empty? &&
      ctx_cross.nil?
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Full API flow: 401 unauthenticated, PATCH /brain, POST /entries, POST /approve, GET /brain + AuditEvents
  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  created_entry_id = nil
  r = run_check('API flow: unauthenticated 401, owner PATCH/POST/approve/GET brain, and AuditEvent trail') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a1.key}/brain"
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a1.key}/brain"

    owner_a_sess.patch base_url,
      params: {
        industry: 'Software Engineering',
        summary: 'Custom B2B engineering studio',
        ai_autonomy_level: 'A2',
        prohibited_claims: ['100% bug-free software']
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    patch_body = JSON.parse(owner_a_sess.response.body)
    patch_ok = owner_a_sess.response.status == 200 &&
               patch_body.dig('profile', 'ai_autonomy_level') == 'A2' &&
               patch_body.dig('profile', 'industry') == 'Software Engineering'

    owner_a_sess.post "#{base_url}/entries",
      params: { category: 'faq', title: 'Turnaround SLA', content: 'Standard delivery is 2-4 weeks.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    entry_body = JSON.parse(owner_a_sess.response.body)
    created_entry_id = entry_body.dig('entry', 'id')
    create_ok = owner_a_sess.response.status == 201 && entry_body.dig('entry', 'status') == 'draft'

    # Before approval, approved_context must NOT contain the draft entry
    owner_a_sess.get base_url, headers: { 'Accept' => 'application/json' }
    before_approve_empty = JSON.parse(owner_a_sess.response.body).dig('approved_context', 'approved_entries').empty?

    owner_a_sess.post "#{base_url}/entries/#{created_entry_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    approve_body = JSON.parse(owner_a_sess.response.body)
    approve_ok = owner_a_sess.response.status == 200 && approve_body.dig('entry', 'status') == 'approved'

    owner_a_sess.get base_url, headers: { 'Accept' => 'application/json' }
    after_body = JSON.parse(owner_a_sess.response.body)
    after_ok = owner_a_sess.response.status == 200 &&
               after_body.dig('approved_context', 'approved_entries').map { |e| e['id'] } == [created_entry_id]

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a1.id).pluck(:action)
    audits_ok = %w[brain.profile_updated brain.entry_created brain.entry_approved].all? { |a| actions.include?(a) }

    unauth_ok && patch_ok && create_ok && before_approve_empty && approve_ok && after_ok && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Negative authorization: member read allowed / mutations 403; cross-tenant read/write/approve 403
  r = run_check('Negative authorization: member denied mutations (403); cross-tenant denied read/write/approve (403)') do
    base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a1.key}/brain"

    member_a_sess.get base_url, headers: { 'Accept' => 'application/json' }
    member_read_ok = member_a_sess.response.status == 200

    member_a_sess.patch base_url,
      params: { industry: 'Tampered' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_patch_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{base_url}/entries",
      params: { category: 'faq', title: 'Unauthorized', content: 'Nope' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_entry_denied = member_a_sess.response.status == 403

    owner_b_sess.get base_url, headers: { 'Accept' => 'application/json' }
    cross_read_denied = owner_b_sess.response.status == 403

    owner_b_sess.patch base_url,
      params: { industry: 'Cross Tenant' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_patch_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{base_url}/entries/#{created_entry_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_approve_denied = owner_b_sess.response.status == 403

    member_read_ok && member_patch_denied && member_entry_denied &&
      cross_read_denied && cross_patch_denied && cross_approve_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Entry.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Profile.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 5.1 verification failed (#{failed} failed)" if failed > 0
