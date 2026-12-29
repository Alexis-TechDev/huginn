# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R2 Stage 5.2:
# AI Worker Roles, A0-A5 Autonomy Policy Guard, Draft Task Runs, and /ai_tasks API.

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
    email: "s52_#{tag}_#{suffix}@example.test",
    username: "s52_#{tag}_#{suffix}",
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
created_roles = []

begin
  owner_a = create_test_user!('owner_a')
  member_a = create_test_user!('member_a')
  owner_b = create_test_user!('owner_b')
  created_users.concat([owner_a, member_a, owner_b])

  acct_a = RevenueOS::CustomerAccount.create!(name: 'AI Alpha', slug: "s52-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'AI Beta', slug: "s52-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'AI Workspace A', key: "s52-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'AI Workspace B', key: "s52-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  role_a1 = RevenueOS::AI::WorkerRole.create!(
    key: "sdr_researcher_#{SecureRandom.hex(3)}",
    name: 'SDR Researcher',
    department: 'sales',
    min_autonomy_level: 'A1',
    active: true
  )
  role_a3 = RevenueOS::AI::WorkerRole.create!(
    key: "campaign_operator_#{SecureRandom.hex(3)}",
    name: 'Campaign Operator',
    department: 'marketing',
    min_autonomy_level: 'A3',
    active: true
  )
  created_roles.concat([role_a1, role_a3])

  brain_a = RevenueOS::Brain::Profile.create!(
    customer_account: acct_a,
    business: ws_a,
    industry: 'Real Estate',
    ai_autonomy_level: 'A1',
    prohibited_claims: ['Guaranteed 10x ROI']
  )
  approved_entry = brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'offer',
    title: 'Verified Land Inspection', content: 'Verified title checks in Rivers State.',
    status: 'approved', created_by_user: owner_a, approved_by_user: owner_a, approved_at: Time.current
  )
  brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'pricing_rule',
    title: 'Internal Draft Price', content: 'Do not expose draft pricing.',
    status: 'draft', created_by_user: owner_a
  )

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}/ai_tasks"

  # 1. A0 autonomy fails closed; A1 workspace denied A3 worker role
  r = run_check('Autonomy guard blocks A0 execution and denies A3 worker role on an A1 workspace') do
    brain_a.update!(ai_autonomy_level: 'A0')
    a0_service_blocked = expect_error(RevenueOS::AI::TaskRunner::AutonomyDisabledError) do
      RevenueOS::AI::TaskRunner.run_draft!(
        actor: owner_a, account: acct_a, business: ws_a,
        worker_role_key: role_a1.key, task_type: 'lead_brief'
      )
    end

    owner_a_sess.post base_url,
      params: { worker_role_key: role_a1.key, task_type: 'lead_brief' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    a0_api_blocked = owner_a_sess.response.status == 403

    brain_a.update!(ai_autonomy_level: 'A1')
    a3_service_blocked = expect_error(RevenueOS::AI::TaskRunner::AutonomyInsufficientError) do
      RevenueOS::AI::TaskRunner.run_draft!(
        actor: owner_a, account: acct_a, business: ws_a,
        worker_role_key: role_a3.key, task_type: 'campaign_launch'
      )
    end

    owner_a_sess.post base_url,
      params: { worker_role_key: role_a3.key, task_type: 'campaign_launch' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    a3_api_blocked = owner_a_sess.response.status == 403

    a0_service_blocked && a0_api_blocked && a3_service_blocked && a3_api_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. A1 workspace triggers draft task run grounded ONLY in approved Brain entries + audit trail
  task1_id = nil
  r = run_check('A1 workspace creates draft TaskRun (201, awaiting_approval) using ONLY approved Brain entries + audit') do
    owner_a_sess.post base_url,
      params: {
        worker_role_key: role_a1.key,
        task_type: 'prospect_qualification_brief',
        input_payload: { lead_title: 'Port Harcourt Warehouse Inquiry' }
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    body = JSON.parse(owner_a_sess.response.body)
    task = body['ai_task']
    task1_id = task&.fetch('id', nil)

    approved_ids = task&.dig('brain_context_snapshot', 'approved_entries')&.map { |e| e['id'] }
    audit_created = RevenueOS::AuditEvent.where(
      customer_account_id: acct_a.id,
      business_id: ws_a.id,
      action: 'ai_task.draft_created',
      target_id: task1_id
    ).exists?

    owner_a_sess.response.status == 201 &&
      task['status'] == 'awaiting_approval' &&
      task['autonomy_level_snapshot'] == 'A1' &&
      approved_ids == [approved_entry.id] &&
      task.dig('draft_output', 'mode') == 'draft_simulation' &&
      audit_created
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Owner approves & rejects task runs, blocks double-review (422), and records AuditEvents
  r = run_check('Owner approves/rejects TaskRuns under lock, blocks double-review (422), and records audits') do
    owner_a_sess.post "#{base_url}/#{task1_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    approve_ok = owner_a_sess.response.status == 200 &&
                 JSON.parse(owner_a_sess.response.body).dig('ai_task', 'status') == 'approved'

    # Double review fails closed with 422
    owner_a_sess.post "#{base_url}/#{task1_id}/reject",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    double_review_blocked = owner_a_sess.response.status == 422

    # Create a 2nd task run and reject it
    owner_a_sess.post base_url,
      params: { worker_role_key: role_a1.key, task_type: 'followup_draft' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    task2_id = JSON.parse(owner_a_sess.response.body).dig('ai_task', 'id')

    owner_a_sess.post "#{base_url}/#{task2_id}/reject",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    reject_ok = owner_a_sess.response.status == 200 &&
                JSON.parse(owner_a_sess.response.body).dig('ai_task', 'status') == 'rejected'

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    approve_ok && double_review_blocked && reject_ok &&
      actions.include?('ai_task.approved') && actions.include?('ai_task.rejected')
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Negative authorization: unauthenticated 401 + no-store, member review 403, cross-tenant 403
  r = run_check('Negative auth: unauthenticated 401 + no-store, member denied approve/reject (403), cross-tenant denied (403)') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get base_url
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    # Member can list & request draft, but cannot approve/reject
    member_a_sess.get base_url, headers: { 'Accept' => 'application/json' }
    member_list_ok = member_a_sess.response.status == 200

    member_a_sess.post base_url,
      params: { worker_role_key: role_a1.key, task_type: 'member_draft' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_task_id = JSON.parse(member_a_sess.response.body).dig('ai_task', 'id')
    member_create_ok = member_a_sess.response.status == 201

    member_a_sess.post "#{base_url}/#{member_task_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_approve_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{base_url}/#{member_task_id}/reject",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_reject_denied = member_a_sess.response.status == 403

    # Cross-tenant owner B denied read, create, and approve on Account A
    owner_b_sess.get base_url, headers: { 'Accept' => 'application/json' }
    cross_read_denied = owner_b_sess.response.status == 403

    owner_b_sess.post base_url,
      params: { worker_role_key: role_a1.key, task_type: 'cross_hijack' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_create_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{base_url}/#{member_task_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_approve_denied = owner_b_sess.response.status == 403

    unauth_ok && member_list_ok && member_create_ok &&
      member_approve_denied && member_reject_denied &&
      cross_read_denied && cross_create_denied && cross_approve_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::AI::TaskRun.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Entry.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Profile.where(customer_account_id: acct_ids).delete_all
  created_roles.uniq.each { |role| role.destroy if role&.persisted? }
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 5.2 verification failed (#{failed} failed)" if failed > 0
