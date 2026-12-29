# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R3 Stage 9.1:
# Offerings Catalogue, Appointments, Draft Proposals, and audited JSON APIs.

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
    email: "s91_#{tag}_#{suffix}@example.test",
    username: "s91_#{tag}_#{suffix}",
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Conv Alpha', slug: "s91-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Conv Beta', slug: "s91-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Homes', key: "s91-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Studio', key: "s91-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  deal_a = RevenueOS::Sales::Deal.create!(
    customer_account: acct_a, business: ws_a, owner_user: owner_a,
    title: 'GRA Duplex Purchase', stage: 'proposal', value_minor: 85_000_000
  )
  deal_b = RevenueOS::Sales::Deal.create!(
    customer_account: acct_b, business: ws_b, owner_user: owner_b,
    title: 'Beta Deal', stage: 'discovery', value_minor: 5_000_000
  )

  # 1. Model & PG constraints (SKU uniqueness, non-negative prices, duration 1..480, cross-workspace deal rejected)
  r = run_check('Offering, Appointment & Proposal enforce SKU uniqueness, minor-unit/duration bounds, and tenant consistency') do
    o1 = RevenueOS::Sales::Offering.create!(
      customer_account: acct_a, business: ws_a, sku_code: 'PLOT-GRA-01',
      name: 'GRA Commercial Plot', category: 'property', unit_price_minor: 25_000_000
    )
    dup_sku = !RevenueOS::Sales::Offering.new(
      customer_account: acct_a, business: ws_a, sku_code: 'PLOT-GRA-01',
      name: 'Dup', category: 'property', unit_price_minor: 100
    ).valid?
    neg_price = !RevenueOS::Sales::Offering.new(
      customer_account: acct_a, business: ws_a, sku_code: 'NEG-01',
      name: 'Neg', category: 'service', unit_price_minor: -10
    ).valid?
    bad_duration = !RevenueOS::Sales::Appointment.new(
      customer_account: acct_a, business: ws_a, assigned_user: owner_a,
      title: 'Too Long', appointment_type: 'inspection', scheduled_at: 1.day.from_now, duration_minutes: 600
    ).valid?
    cross_deal_appt = !RevenueOS::Sales::Appointment.new(
      customer_account: acct_a, business: ws_a, deal: deal_b, assigned_user: owner_a,
      title: 'Cross Deal', appointment_type: 'inspection', scheduled_at: 1.day.from_now, duration_minutes: 30
    ).valid?
    cross_deal_prop = !RevenueOS::Sales::Proposal.new(
      customer_account: acct_a, business: ws_a, deal: deal_b, created_by_user: owner_a,
      title: 'Cross Prop', total_minor: 1000, line_items: []
    ).valid?

    o1.persisted? && dup_sku && neg_price && bad_duration && cross_deal_appt && cross_deal_prop
  end
  r == 1 ? passed += 1 : failed += 1

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  ws_base = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}"
  prop_id = nil

  # 2. Full API flow: 401 unauth, offering (201), appointment (201 -> completed 200), proposal (201 -> accepted 200, terminal blocked 422), audits
  r = run_check('API flow: 401 unauth, offering/appointment/proposal lifecycle, terminal proposal lock (422), and AuditEvents') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get "#{ws_base}/offerings"
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    # Owner creates offering
    owner_a_sess.post "#{ws_base}/offerings",
      params: { sku_code: 'SVC-SURVEY-01', name: 'Land Survey Package', category: 'package', unit_price_minor: 750_000 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    off_ok = owner_a_sess.response.status == 201 &&
             JSON.parse(owner_a_sess.response.body).dig('offering', 'sku_code') == 'SVC-SURVEY-01'

    # Member books deal-linked appointment and marks completed
    member_a_sess.post "#{ws_base}/appointments",
      params: {
        deal_id: deal_a.id,
        title: 'Site Inspection - Phase 2',
        appointment_type: 'inspection',
        scheduled_at: 2.days.from_now.iso8601,
        duration_minutes: 60,
        location_or_link: 'Port Harcourt GRA'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    appt_id = JSON.parse(member_a_sess.response.body).dig('appointment', 'id')
    appt_create_ok = member_a_sess.response.status == 201 && appt_id.present?

    member_a_sess.patch "#{ws_base}/appointments/#{appt_id}/status",
      params: { status: 'completed' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    appt_done_ok = member_a_sess.response.status == 200 &&
                   JSON.parse(member_a_sess.response.body).dig('appointment', 'status') == 'completed'

    # Owner creates draft proposal, transitions to accepted, then terminal transition fails (422)
    owner_a_sess.post "#{ws_base}/proposals",
      params: {
        deal_id: deal_a.id,
        title: 'GRA Duplex Offer Proposal',
        total_minor: 85_000_000,
        line_items: [{ sku: 'PLOT-GRA-01', qty: 1, unit_price_minor: 85_000_000 }],
        terms_summary: '50% deposit upon title verification.'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    prop_body = JSON.parse(owner_a_sess.response.body)['proposal']
    prop_id = prop_body&.fetch('id', nil)
    prop_create_ok = owner_a_sess.response.status == 201 && prop_body['status'] == 'draft'

    owner_a_sess.patch "#{ws_base}/proposals/#{prop_id}/status",
      params: { status: 'accepted' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    acc_body = JSON.parse(owner_a_sess.response.body)['proposal']
    prop_accept_ok = owner_a_sess.response.status == 200 && acc_body['status'] == 'accepted' && acc_body['decided_at'].present?

    owner_a_sess.patch "#{ws_base}/proposals/#{prop_id}/status",
      params: { status: 'declined' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    terminal_blocked = owner_a_sess.response.status == 422

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    expected_audits = %w[offering.created appointment.created appointment.status_updated proposal.created proposal.status_updated]
    audits_ok = expected_audits.all? { |a| actions.include?(a) }

    unauth_ok && off_ok && appt_create_ok && appt_done_ok &&
      prop_create_ok && prop_accept_ok && terminal_blocked && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Negative auth: member denied offering/proposal mutations (403); cross-tenant denied all endpoints (403)
  r = run_check('Negative auth: member denied offering/proposal mutations (403); cross-tenant denied all endpoints (403)') do
    member_a_sess.post "#{ws_base}/offerings",
      params: { sku_code: 'UNAUTH-01', name: 'Nope', category: 'service', unit_price_minor: 100 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_off_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{ws_base}/proposals",
      params: { deal_id: deal_a.id, title: 'Nope', total_minor: 100 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_prop_denied = member_a_sess.response.status == 403

    member_a_sess.patch "#{ws_base}/proposals/#{prop_id}/status",
      params: { status: 'ready' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_prop_stat_denied = member_a_sess.response.status == 403

    owner_b_sess.get "#{ws_base}/offerings", headers: { 'Accept' => 'application/json' }
    c_off_denied = owner_b_sess.response.status == 403

    owner_b_sess.get "#{ws_base}/appointments", headers: { 'Accept' => 'application/json' }
    c_appt_denied = owner_b_sess.response.status == 403

    owner_b_sess.get "#{ws_base}/proposals", headers: { 'Accept' => 'application/json' }
    c_prop_denied = owner_b_sess.response.status == 403

    m_off_denied && m_prop_denied && m_prop_stat_denied && c_off_denied && c_appt_denied && c_prop_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::Proposal.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::Appointment.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::Offering.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::Deal.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 9.1 verification failed (#{failed} failed)" if failed > 0
