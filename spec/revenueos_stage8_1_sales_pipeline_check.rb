# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R3 Stage 8.1:
# Sales Pipeline, Opportunity-to-Deal atomic conversion, immutable EngagementNotes, and /deals API.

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
    email: "s81_#{tag}_#{suffix}@example.test",
    username: "s81_#{tag}_#{suffix}",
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Sales Alpha', slug: "s81-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Sales Beta', slug: "s81-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Sales', key: "s81-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Sales', key: "s81-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  opp_qualified = RevenueOS::Discovery::Opportunity.create!(
    customer_account: acct_a, business: ws_a, created_by_user: owner_a,
    source_channel: 'inbound_form', title: 'Enterprise ERP Build',
    prospect_name: 'Tunde Bello', prospect_company: 'Apex Holdings',
    signal_text: 'Need full proposal and budget quote.', score_total: 80, status: 'qualified'
  )
  opp_new = RevenueOS::Discovery::Opportunity.create!(
    customer_account: acct_a, business: ws_a, created_by_user: owner_a,
    source_channel: 'manual', title: 'Unqualified Signal',
    signal_text: 'Early inquiry.', score_total: 25, status: 'new'
  )

  # 1. Model & PG constraints + EngagementNote immutability
  r = run_check('Deal & EngagementNote enforce stage/value_minor/note_type checks, cross-account isolation, and note immutability') do
    bad_stage = !RevenueOS::Sales::Deal.new(
      customer_account: acct_a, business: ws_a, owner_user: owner_a,
      title: 'Bad', stage: 'bogus', value_minor: 1000
    ).valid?
    neg_val = !RevenueOS::Sales::Deal.new(
      customer_account: acct_a, business: ws_a, owner_user: owner_a,
      title: 'Neg', stage: 'discovery', value_minor: -1
    ).valid?
    cross_biz = !RevenueOS::Sales::Deal.new(
      customer_account: acct_a, business: ws_b, owner_user: owner_a,
      title: 'Cross', stage: 'discovery', value_minor: 1000
    ).valid?

    standalone = RevenueOS::Sales::Deal.create!(
      customer_account: acct_a, business: ws_a, owner_user: owner_a,
      title: 'Immutability Test Deal', stage: 'discovery', value_minor: 500_000
    )
    note = RevenueOS::Sales::EngagementNote.create!(
      customer_account: acct_a, business: ws_a, deal: standalone,
      author_user: owner_a, note_type: 'note', body: 'Initial discovery call notes.', created_at: Time.current
    )
    note_update_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { note.update!(body: 'Tampered') }
    note_destroy_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { note.destroy! }

    bad_stage && neg_val && cross_biz && note_update_blocked && note_destroy_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}/deals"
  converted_deal_id = nil

  # 2. DealConverter & API flow: unauth 401, reject new opp (422), convert qualified opp (201), double-convert blocked (422), stage->won, draft_whatsapp note, audits
  r = run_check('API & DealConverter flow: 401 unauth, convert qualified opp (201), block non-qualified/double convert (422), stage->won, draft note + audits') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get base_url
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    # Converting 'new' opportunity fails with 422
    owner_a_sess.post "#{base_url}/convert_opportunity",
      params: { opportunity_id: opp_new.id, value_minor: 1_000_000, currency: 'NGN' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    new_opp_blocked = owner_a_sess.response.status == 422

    # Converting 'qualified' opportunity succeeds (201)
    owner_a_sess.post "#{base_url}/convert_opportunity",
      params: { opportunity_id: opp_qualified.id, value_minor: 15_000_000, currency: 'NGN' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    deal_body = JSON.parse(owner_a_sess.response.body)['deal']
    converted_deal_id = deal_body&.fetch('id', nil)
    convert_ok = owner_a_sess.response.status == 201 &&
                 deal_body['value_minor'] == 15_000_000 &&
                 deal_body['stage'] == 'discovery' &&
                 opp_qualified.reload.status == 'converted'

    # Double conversion fails with 422
    owner_a_sess.post "#{base_url}/convert_opportunity",
      params: { opportunity_id: opp_qualified.id, value_minor: 15_000_000 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    double_convert_blocked = owner_a_sess.response.status == 422

    # Update stage -> won sets closed_at
    owner_a_sess.patch "#{base_url}/#{converted_deal_id}/stage",
      params: { stage: 'won' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    won_body = JSON.parse(owner_a_sess.response.body)['deal']
    won_ok = owner_a_sess.response.status == 200 && won_body['stage'] == 'won' && won_body['closed_at'].present?

    # Member appends draft_whatsapp note (201)
    member_a_sess.post "#{base_url}/#{converted_deal_id}/notes",
      params: { note_type: 'draft_whatsapp', body: 'Draft follow-up message awaiting approval.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    note_ok = member_a_sess.response.status == 201 &&
              JSON.parse(member_a_sess.response.body).dig('note', 'note_type') == 'draft_whatsapp'

    # GET /deals?stage=won returns deal with note
    member_a_sess.get "#{base_url}?stage=won", headers: { 'Accept' => 'application/json' }
    deals_list = JSON.parse(member_a_sess.response.body)['deals']
    list_ok = member_a_sess.response.status == 200 &&
              deals_list.size == 1 &&
              deals_list.first['id'] == converted_deal_id &&
              deals_list.first['notes'].size == 1

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    audits_ok = %w[deal.converted_from_opportunity deal.stage_updated deal.note_created].all? { |a| actions.include?(a) }

    unauth_ok && new_opp_blocked && convert_ok && double_convert_blocked &&
      won_ok && note_ok && list_ok && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Negative authorization: member denied convert_opportunity & stage update (403); cross-tenant denied all endpoints (403)
  r = run_check('Negative auth: member denied convert/stage (403); cross-tenant denied all /deals endpoints (403)') do
    member_a_sess.post "#{base_url}/convert_opportunity",
      params: { opportunity_id: opp_new.id, value_minor: 100 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_convert_denied = member_a_sess.response.status == 403

    member_a_sess.patch "#{base_url}/#{converted_deal_id}/stage",
      params: { stage: 'lost' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_stage_denied = member_a_sess.response.status == 403

    owner_b_sess.get base_url, headers: { 'Accept' => 'application/json' }
    cross_read_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{base_url}/convert_opportunity",
      params: { opportunity_id: opp_new.id, value_minor: 100 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_convert_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{base_url}/#{converted_deal_id}/notes",
      params: { note_type: 'note', body: 'Hijack note' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_note_denied = owner_b_sess.response.status == 403

    member_convert_denied && member_stage_denied &&
      cross_read_denied && cross_convert_denied && cross_note_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::EngagementNote.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Sales::Deal.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Discovery::Opportunity.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 8.1 verification failed (#{failed} failed)" if failed > 0
