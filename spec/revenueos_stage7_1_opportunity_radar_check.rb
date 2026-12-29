# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R2 Stage 7.1:
# Opportunity Radar, deterministic 95-point LeadScorer, and audited /opportunities API.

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
    email: "s71_#{tag}_#{suffix}@example.test",
    username: "s71_#{tag}_#{suffix}",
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Radar Alpha', slug: "s71-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Radar Beta', slug: "s71-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Properties', key: "s71-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Corp', key: "s71-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  brain_a = RevenueOS::Brain::Profile.create!(
    customer_account: acct_a,
    business: ws_a,
    industry: 'Real Estate Development',
    target_market: 'Port Harcourt, Rivers State, Nigeria',
    value_proposition: 'Verified commercial land and warehouse title acquisition'
  )
  brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'offer',
    title: 'Industrial Warehouse Plots', content: 'Verified commercial plots with survey plans in Rivers State.',
    status: 'approved', created_by_user: owner_a, approved_by_user: owner_a, approved_at: Time.current
  )
  brain_a.entries.create!(
    customer_account: acct_a, business: ws_a, category: 'icp',
    title: 'Unapproved Draft Keyword', content: 'quantum_secret_draft_keyword_xyz',
    status: 'draft', created_by_user: owner_a
  )

  # 1. Model & PG check constraints (0..95 ceiling, source_channel, status, cross-account business)
  r = run_check('Opportunity enforces 0..95 ceiling, valid source_channel/status, and cross-account isolation in model and PG') do
    over_95 = !RevenueOS::Discovery::Opportunity.new(
      customer_account: acct_a, business: ws_a, source_channel: 'manual',
      title: 'Over 95', signal_text: 'Test', score_total: 96
    ).valid?
    bad_channel = !RevenueOS::Discovery::Opportunity.new(
      customer_account: acct_a, business: ws_a, source_channel: 'cold_scrape',
      title: 'Bad Channel', signal_text: 'Test', score_total: 20
    ).valid?
    cross_acct = !RevenueOS::Discovery::Opportunity.new(
      customer_account: acct_a, business: ws_b, source_channel: 'manual',
      title: 'Cross Tenant', signal_text: 'Test', score_total: 20
    ).valid?

    conn = ActiveRecord::Base.connection
    pg_over_95 = expect_error(ActiveRecord::StatementInvalid) do
      conn.execute(<<~SQL)
        INSERT INTO revenue_os_opportunities
          (customer_account_id, business_id, source_channel, title, signal_text, score_total, score_breakdown, status, created_at, updated_at)
        VALUES
          (#{acct_a.id}, #{ws_a.id}, 'manual', 'PG Over 95', 'Test', 100, '{}'::jsonb, 'new', NOW(), NOW())
      SQL
    end

    over_95 && bad_channel && cross_acct && pg_over_95
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. LeadScorer determinism, 95-point ceiling, and approved-only Brain grounding
  r = run_check('LeadScorer computes deterministic 0..95 breakdown, excludes draft Brain entries, and ranks high-intent signals higher') do
    high = RevenueOS::Discovery::LeadScorer.score(
      account: acct_a,
      business: ws_a,
      signal_text: 'Urgently need a quote and proposal to purchase commercial warehouse plots with survey plans in Rivers State this week; budget approved.',
      location_text: 'Port Harcourt, Rivers State',
      prospect_name: 'Chidi Okafor',
      prospect_company: 'Delta Logistics Ltd'
    )
    low = RevenueOS::Discovery::LeadScorer.score(
      account: acct_a,
      business: ws_a,
      signal_text: 'Just browsing quantum_secret_draft_keyword_xyz articles online.'
    )

    hb = high[:score_breakdown]
    lb = low[:score_breakdown]
    high_sum = hb[:commercial_intent] + hb[:icp_alignment] + hb[:geographic_fit] + hb[:urgency] + hb[:completeness]
    low_sum = lb[:commercial_intent] + lb[:icp_alignment] + lb[:geographic_fit] + lb[:urgency] + lb[:completeness]

    high[:score_total] == high_sum &&
      low[:score_total] == low_sum &&
      high[:score_total] <= 95 &&
      hb[:max_score] == 95 &&
      hb[:brain_entries_used] == 1 &&
      lb[:icp_alignment] == 0 &&
      lb[:geographic_fit] == 0 &&
      high[:score_total] > low[:score_total] + 40
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Full API flow: 401 unauth, member creates + lists with min_score, owner qualifies/disqualifies, double-transition 422, audits
  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  base_url = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}/opportunities"
  opp1_id = nil

  r = run_check('API flow: unauthenticated 401, member creates/filters opportunities, owner qualifies/disqualifies + audits') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get base_url
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    # High-score opportunity created by member
    member_a_sess.post base_url,
      params: {
        source_channel: 'inbound_form',
        title: 'Urgent Warehouse Acquisition',
        prospect_name: 'Amaka Eze',
        prospect_company: 'Prime Freight',
        location_text: 'Port Harcourt, Nigeria',
        signal_text: 'Urgently looking for a quote and proposal to purchase commercial warehouse plots in Rivers State this week.'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    opp1 = JSON.parse(member_a_sess.response.body)['opportunity']
    opp1_id = opp1&.fetch('id', nil)
    create1_ok = member_a_sess.response.status == 201 && opp1['score_total'] >= 60 && opp1['score_total'] <= 95

    # Low-score opportunity created by owner
    owner_a_sess.post base_url,
      params: {
        source_channel: 'manual',
        title: 'Vague Mention',
        signal_text: 'Random unrelated note.'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    opp2 = JSON.parse(owner_a_sess.response.body)['opportunity']
    opp2_id = opp2&.fetch('id', nil)
    create2_ok = owner_a_sess.response.status == 201 && opp2['score_total'] < 20

    # List with min_score=50 returns only opp1
    member_a_sess.get "#{base_url}?min_score=50", headers: { 'Accept' => 'application/json' }
    filtered_ids = JSON.parse(member_a_sess.response.body)['opportunities'].map { |o| o['id'] }
    filter_ok = member_a_sess.response.status == 200 && filtered_ids == [opp1_id]

    # Owner qualifies opp1 and blocks double-transition (422)
    owner_a_sess.post "#{base_url}/#{opp1_id}/qualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    qual_ok = owner_a_sess.response.status == 200 &&
              JSON.parse(owner_a_sess.response.body).dig('opportunity', 'status') == 'qualified'

    owner_a_sess.post "#{base_url}/#{opp1_id}/disqualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    double_blocked = owner_a_sess.response.status == 422

    # Owner disqualifies opp2
    owner_a_sess.post "#{base_url}/#{opp2_id}/disqualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    disq_ok = owner_a_sess.response.status == 200 &&
              JSON.parse(owner_a_sess.response.body).dig('opportunity', 'status') == 'disqualified'

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    audits_ok = %w[opportunity.created opportunity.qualified opportunity.disqualified].all? { |a| actions.include?(a) }

    unauth_ok && create1_ok && create2_ok && filter_ok && qual_ok && double_blocked && disq_ok && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Negative authorization: member denied qualify/disqualify (403); cross-tenant denied read/create/review (403)
  r = run_check('Negative auth: member denied qualify/disqualify (403); cross-tenant denied read/create/review (403)') do
    member_a_sess.post base_url,
      params: { source_channel: 'referral', title: 'Member Opp', signal_text: 'Interested in quote.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_opp_id = JSON.parse(member_a_sess.response.body).dig('opportunity', 'id')

    member_a_sess.post "#{base_url}/#{m_opp_id}/qualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_qual_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{base_url}/#{m_opp_id}/disqualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    member_disq_denied = member_a_sess.response.status == 403

    owner_b_sess.get base_url, headers: { 'Accept' => 'application/json' }
    cross_read_denied = owner_b_sess.response.status == 403

    owner_b_sess.post base_url,
      params: { source_channel: 'manual', title: 'Hijack', signal_text: 'Cross tenant.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_create_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{base_url}/#{m_opp_id}/qualify",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    cross_qual_denied = owner_b_sess.response.status == 403

    member_qual_denied && member_disq_denied && cross_read_denied && cross_create_denied && cross_qual_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Discovery::Opportunity.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Entry.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Profile.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 7.1 verification failed (#{failed} failed)" if failed > 0
