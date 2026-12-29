# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R4 Stage 10.1:
# Marketing Campaigns, Funnels, atomic LeadCaptureService -> Opportunity + LeadScorer, and APIs.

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
    email: "s101_#{tag}_#{suffix}@example.test",
    username: "s101_#{tag}_#{suffix}",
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

  acct_a = RevenueOS::CustomerAccount.create!(name: 'Mkt Alpha', slug: "s101-alpha-#{SecureRandom.hex(3)}", owner: owner_a, status: 'active')
  acct_b = RevenueOS::CustomerAccount.create!(name: 'Mkt Beta', slug: "s101-beta-#{SecureRandom.hex(3)}", owner: owner_b, status: 'active')
  created_accounts.concat([acct_a, acct_b])

  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: owner_a, role: 'owner', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_a, user: member_a, role: 'member', status: 'active')
  RevenueOS::AccountMembership.create!(customer_account: acct_b, user: owner_b, role: 'owner', status: 'active')

  ws_a = RevenueOS::WorkspaceProvisioner.create!(actor: owner_a, account: acct_a, name: 'Alpha Growth', key: "s101-a-#{SecureRandom.hex(3)}").business
  ws_b = RevenueOS::WorkspaceProvisioner.create!(actor: owner_b, account: acct_b, name: 'Beta Growth', key: "s101-b-#{SecureRandom.hex(3)}").business
  created_businesses.concat([ws_a, ws_b])

  LeadIntelligence::Membership.create!(user: member_a, business: ws_a, role: 'member')

  RevenueOS::Brain::Profile.create!(
    customer_account: acct_a,
    business: ws_a,
    industry: 'Software Engineering',
    target_market: 'Lagos, Port Harcourt, Nigeria',
    value_proposition: 'Enterprise web platforms and revenue automation'
  )

  camp_b = RevenueOS::Marketing::Campaign.create!(
    customer_account: acct_b, business: ws_b, created_by_user: owner_b,
    name: 'Beta Launch', channel: 'social', objective: 'lead_generation', budget_minor: 100_000
  )

  # 1. Model constraints & InboundSubmission immutability
  r = run_check('Campaign, Funnel & InboundSubmission enforce slug uniqueness, budget >= 0, cross-workspace rejection, and immutability') do
    neg_budget = !RevenueOS::Marketing::Campaign.new(
      customer_account: acct_a, business: ws_a, created_by_user: owner_a,
      name: 'Neg', channel: 'social', objective: 'lead_generation', budget_minor: -5
    ).valid?
    cross_camp = !RevenueOS::Marketing::Funnel.new(
      customer_account: acct_a, business: ws_a, campaign: camp_b, created_by_user: owner_a,
      slug: 'cross-camp', name: 'Cross', funnel_type: 'landing_page', headline: 'Hi', cta_text: 'Go'
    ).valid?

    f_test = RevenueOS::Marketing::Funnel.create!(
      customer_account: acct_a, business: ws_a, created_by_user: owner_a,
      slug: 'unique-slug-1', name: 'Test Funnel', funnel_type: 'landing_page',
      headline: 'Book a demo', cta_text: 'Start now', status: 'published', published_at: Time.current
    )
    dup_slug = !RevenueOS::Marketing::Funnel.new(
      customer_account: acct_a, business: ws_a, created_by_user: owner_a,
      slug: 'unique-slug-1', name: 'Dup', funnel_type: 'landing_page', headline: 'Hi', cta_text: 'Go'
    ).valid?

    sub = RevenueOS::Marketing::InboundSubmission.create!(
      customer_account: acct_a, business: ws_a, funnel: f_test,
      prospect_name: 'Immutable Lead', message: 'Need quote.', created_at: Time.current
    )
    upd_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { sub.update!(message: 'Tampered') }
    del_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { sub.destroy! }

    neg_budget && cross_camp && dup_slug && upd_blocked && del_blocked
  end
  r == 1 ? passed += 1 : failed += 1

  owner_a_sess, owner_a_csrf = sign_in_session(owner_a)
  member_a_sess, member_a_csrf = sign_in_session(member_a)
  owner_b_sess, owner_b_csrf = sign_in_session(owner_b)

  ws_base = "/api/v1/revenue_os/accounts/#{acct_a.slug}/workspaces/#{ws_a.key}"
  funnel_id = nil

  # 2. Full API & LeadCaptureService flow
  r = run_check('API & LeadCapture flow: 401 unauth, draft funnel blocks capture (422), publish (200), capture creates scored Opportunity + AuditEvents') do
    anon = ActionDispatch::Integration::Session.new(Rails.application)
    anon.host! 'localhost'
    anon.get "#{ws_base}/campaigns"
    unauth_ok = anon.response.status == 401 && anon.response.headers['Cache-Control'].to_s.include?('no-store')

    owner_a_sess.post "#{ws_base}/campaigns",
      params: { name: 'Q1 B2B Inbound', channel: 'organic_search', objective: 'lead_generation', budget_minor: 5_000_000 }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    camp_id = JSON.parse(owner_a_sess.response.body).dig('campaign', 'id')
    camp_ok = owner_a_sess.response.status == 201 && camp_id.present?

    owner_a_sess.post "#{ws_base}/funnels",
      params: {
        campaign_id: camp_id,
        slug: 'q1-automation-audit',
        name: 'Q1 Automation Audit',
        funnel_type: 'consultation_booking',
        headline: 'Automate your B2B revenue pipeline',
        cta_text: 'Request proposal'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    funnel_id = JSON.parse(owner_a_sess.response.body).dig('funnel', 'id')
    funnel_ok = owner_a_sess.response.status == 201 && funnel_id.present?

    # Submitting to draft funnel fails closed with 422
    member_a_sess.post "#{ws_base}/funnels/#{funnel_id}/submissions",
      params: { prospect_name: 'Draft Test', message: 'Should fail on draft funnel.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    draft_blocked = member_a_sess.response.status == 422

    # Owner publishes funnel (200); double publish fails (422)
    owner_a_sess.post "#{ws_base}/funnels/#{funnel_id}/publish",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    pub_ok = owner_a_sess.response.status == 200 &&
             JSON.parse(owner_a_sess.response.body).dig('funnel', 'status') == 'published'

    owner_a_sess.post "#{ws_base}/funnels/#{funnel_id}/publish",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => owner_a_csrf }
    double_pub_blocked = owner_a_sess.response.status == 422

    # Member captures inbound lead -> atomically creates scored Opportunity (0..95) + InboundSubmission
    member_a_sess.post "#{ws_base}/funnels/#{funnel_id}/submissions",
      params: {
        prospect_name: 'Ngozi Adeyemi',
        prospect_company: 'Meridian Logistics',
        prospect_email: 'ngozi@meridian.test',
        location_text: 'Lagos, Nigeria',
        message: 'Urgently need a quote and proposal for enterprise web platform and revenue automation this week.'
      }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    cap_body = JSON.parse(member_a_sess.response.body)
    opp = cap_body['opportunity']
    sub = cap_body['submission']
    capture_ok = member_a_sess.response.status == 201 &&
                 sub['opportunity_id'] == opp['id'] &&
                 opp['source_channel'] == 'inbound_form' &&
                 opp['score_total'] >= 50 && opp['score_total'] <= 95

    actions = RevenueOS::AuditEvent.where(customer_account_id: acct_a.id, business_id: ws_a.id).pluck(:action)
    expected = %w[marketing.campaign_created marketing.funnel_created marketing.funnel_published marketing.inbound_captured]
    audits_ok = expected.all? { |a| actions.include?(a) }

    unauth_ok && camp_ok && funnel_ok && draft_blocked && pub_ok && double_pub_blocked && capture_ok && audits_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Negative auth: member denied campaign/funnel mutations (403); cross-tenant denied all endpoints (403)
  r = run_check('Negative auth: member denied campaign/funnel create/publish (403); cross-tenant denied all endpoints (403)') do
    member_a_sess.post "#{ws_base}/campaigns",
      params: { name: 'Unauth', channel: 'social', objective: 'awareness' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_camp_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{ws_base}/funnels",
      params: { slug: 'unauth-funnel', name: 'Unauth', funnel_type: 'landing_page', headline: 'No', cta_text: 'No' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_fun_denied = member_a_sess.response.status == 403

    member_a_sess.post "#{ws_base}/funnels/#{funnel_id}/publish",
      headers: { 'Accept' => 'application/json', 'X-CSRF-Token' => member_a_csrf }
    m_pub_denied = member_a_sess.response.status == 403

    owner_b_sess.get "#{ws_base}/campaigns", headers: { 'Accept' => 'application/json' }
    c_camp_denied = owner_b_sess.response.status == 403

    owner_b_sess.get "#{ws_base}/funnels", headers: { 'Accept' => 'application/json' }
    c_fun_denied = owner_b_sess.response.status == 403

    owner_b_sess.post "#{ws_base}/funnels/#{funnel_id}/submissions",
      params: { prospect_name: 'Hijack', message: 'Cross tenant.' }.to_json,
      headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'X-CSRF-Token' => owner_b_csrf }
    c_sub_denied = owner_b_sess.response.status == 403

    m_camp_denied && m_fun_denied && m_pub_denied && c_camp_denied && c_fun_denied && c_sub_denied
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::AuditEvent.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Marketing::InboundSubmission.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Marketing::Funnel.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Marketing::Campaign.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Discovery::Opportunity.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Brain::Profile.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_businesses.uniq.each { |b| b.destroy if b&.persisted? }
  LeadIntelligence::Membership.where(user_id: created_users.map(&:id)).delete_all
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 10.1 verification failed (#{failed} failed)" if failed > 0
