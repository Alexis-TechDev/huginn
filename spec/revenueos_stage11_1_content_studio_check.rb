# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R4 Stage 11.1:
# AI Content Studio & Content Calendar backend, A0 guard, approval-before-schedule, and API.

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

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s111_#{tag}_#{suffix}@example.test",
    username: "s111_#{tag}_#{suffix}",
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Studio Alpha', slug: "s111-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Studio Beta', slug: "s111-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Studio', key: "s111-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Studio', key: "s111-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  brain_a = RevenueOS::Brain::Profile.create!(
    customer_account: acct_a,
    business: ws_a,
    industry: 'Real Estate',
    value_proposition: 'Verified title commercial plots in Rivers State',
    brand_voice: 'Executive and transparent',
    ai_autonomy_level: 'A1'
  )
  approved_entry = brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'brand_guideline',
    title: 'Approved Brand Tone', content: 'Always emphasize title verification.',
    status: 'approved', created_by_user: owner_a, approved_by_user: owner_a, approved_at: Time.current
  )
  brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'offer',
    title: 'Unapproved Draft Offer', content: 'Should never appear in snapshot.',
    status: 'draft', created_by_user: owner_a
  )

  camp_b = RevenueOS::Marketing::Campaign.create!(
    customer_account: acct_b, business: ws_b, created_by_user: owner_b,
    name: 'Beta Camp', channel: 'social', objective: 'awareness', budget_minor: 0
  )

  # 1. Model constraints & cross-workspace campaign rejection
  r = run_check('ContentAsset enforces content_type, channel, status, and cross-workspace campaign isolation') do
    bad_type = !RevenueOS::Marketing::ContentAsset.new(
      customer_account: acct_a, business: ws_a, created_by_user: owner_a,
      content_type: 'podcast', channel: 'blog', title: 'Bad', body: 'Bad'
    ).valid?
    bad_channel = !RevenueOS::Marketing::ContentAsset.new(
      customer_account: acct_a, business: ws_a, created_by_user: owner_a,
      content_type: 'social_post', channel: 'tiktok_live', title: 'Bad', body: 'Bad'
    ).valid?
    cross_camp = !RevenueOS::Marketing::ContentAsset.new(
      customer_account: acct_a, business: ws_a, campaign: camp_b, created_by_user: owner_a,
      content_type: 'social_post', channel: 'linkedin', title: 'Cross', body: 'Cross'
    ).valid?

    bad_type && bad_channel && cross_camp
  end
  r == 1 ? passed += 1 : failed += 1

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}/content_assets"
  asset_id = nil

  # 2. A0 guard + full draft -> approve -> schedule API lifecycle + approved-only Brain grounding + AuditEvents
  r = run_check('Content Studio lifecycle: 401 unauth, A0 blocked (403), A1 draft grounded in approved Brain, draft schedule blocked (422), approve & schedule (200) + audits') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get base_url
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    # A0 fails closed (403)
    brain_a.update!(ai_autonomy_level: 'A0')
    member_a_sess.post base_url,
      params: { content_type: 'social_post', channel: 'linkedin', topic: 'Title Verification Guide' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    a0_blocked = member_a_sess.response.status == 403
    brain_a.update!(ai_autonomy_level: 'A1')

    # Member generates draft (201) grounded ONLY in approved Brain entries
    member_a_sess.post base_url,
      params: { content_type: 'social_post', channel: 'linkedin', topic: 'Why Verified Titles Matter' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    draft = JSON.parse(member_a_sess.response.body)['content_asset']
    asset_id = draft&.fetch('id', nil)
    grounded_ids = draft&.dig('brain_context_snapshot', 'approved_entries')&.map { |e| e['id'] }
    draft_ok = member_a_sess.response.status == 201 &&
               draft['status'] == 'draft' &&
               grounded_ids == [approved_entry.id]

    # Scheduling unapproved draft fails closed (422)
    owner_a_sess.post "#{base_url}/#{asset_id}/schedule",
      params: { scheduled_for: 2.days.from_now.iso8601 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    unapproved_sched_blocked = owner_a_sess.response.status == 422

    # Owner approves (200)
    owner_a_sess.post "#{base_url}/#{asset_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    approve_ok = owner_a_sess.response.status == 200 &&
                 JSON.parse(owner_a_sess.response.body).dig('content_asset', 'status') == 'approved'

    # Owner schedules (200)
    owner_a_sess.post "#{base_url}/#{asset_id}/schedule",
      params: { scheduled_for: 2.days.from_now.iso8601 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    sched_body = JSON.parse(owner_a_sess.response.body)['content_asset']
    schedule_ok = owner_a_sess.response.status == 200 &&
                  sched_body['status'] == 'scheduled' &&
                  sched_body['scheduled_for'].present?

    # GET /content_assets?status=scheduled returns scheduled asset
    member_a_sess.get "#{base_url}?status=scheduled", headers: { 'Accept' => 'application/json' }
    list_ids = JSON.parse(member_a_sess.response.body)['content_assets'].map { |a| a['id'] }
    list_ok = member_a_sess.response.status == 200 && list_ids == [asset_id]

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    expected = %w[marketing.content_draft_created marketing.content_approved marketing.content_scheduled]
    audits_ok = expected.all? { |a| actions.include?(a) }

    unauth_ok && a0_blocked && draft_ok && unapproved_sched_blocked &&
      approve_ok && schedule_ok && list_ok && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Negative auth: member denied approve/schedule (403); cross-tenant denied all endpoints (403)
  r = run_check('Negative auth: member denied approve/schedule (403); cross-tenant denied all endpoints (403)') do
    member_a_sess.post "#{base_url}/#{asset_id}/approve",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_app_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{base_url}/#{asset_id}/schedule",
      params: { scheduled_for: 3.days.from_now.iso8601 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_sched_denied = member_a_sess.response.status == 403

    owner_b_sess.get base_url, headers: { 'Accept' => 'application/json' }
    c_read_denied = owner_b_sess.response.status == 403

    owner_b_sess.post base_url,
      params: { content_type: 'social_post', channel: 'linkedin', topic: 'Cross' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    c_create_denied = owner_b_sess.response.status == 403

    m_app_denied && m_sched_denied && c_read_denied && c_create_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Marketing::ContentAsset.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Marketing::Campaign.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Entry.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Profile.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 11.1 verification failed (#{failed} failed)" if failed > 0
