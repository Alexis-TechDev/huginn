# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R7 Stage 16.3:
# Mandatory Devise :confirmable & 'try-huginn' Fallback Removal.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'json'
require 'securerandom'

ActionMailer::Base.delivery_method = :test
ActionMailer::Base.perform_deliveries = true
ActionMailer::Base.deliveries.clear

puts '=== DFS RevenueOS R7 Stage 16.3: Mandatory :confirmable & try-huginn Removal Verification ==='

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

def extract_csrf(body)
  if (m = body.match(/name="csrf-token"\s+content="([^"]+)"/))
    m[1]
  elsif (m = body.match(/name="authenticity_token"\s+value="([^"]+)"/))
    m[1]
  end
end

# 1. Devise :confirmable configuration & schema checks
puts "\n--- 1. Unconditional :confirmable & Schema Verification ---"
(assert_eq('User.devise_modules includes :confirmable unconditionally', User.devise_modules.include?(:confirmable), true) ? passed += 1 : failed += 1)
(assert_eq('Devise.allow_unconfirmed_access_for == 0.days', Devise.allow_unconfirmed_access_for, 0.days) ? passed += 1 : failed += 1)
(assert_eq('Devise.reconfirmable == true', Devise.reconfirmable, true) ? passed += 1 : failed += 1)
(assert_eq('Devise.confirm_within == 3.days', Devise.confirm_within, 3.days) ? passed += 1 : failed += 1)

cols = ActiveRecord::Base.connection.columns(:users).map(&:name)
confirm_cols_ok = %w[confirmation_token confirmed_at confirmation_sent_at unconfirmed_email].all? { |c| cols.include?(c) }
confirm_idx_ok = ActiveRecord::Base.connection.indexes(:users).any? { |idx| idx.columns == ['confirmation_token'] && idx.unique }
(assert_true('users table has all 4 Devise confirmable columns', confirm_cols_ok) ? passed += 1 : failed += 1)
(assert_true('users table has unique index on confirmation_token', confirm_idx_ok) ? passed += 1 : failed += 1)

# 2. 'try-huginn' fallback removal & fail-closed ENV['INVITATION_CODE'] checks
puts "\n--- 2. try-huginn Fallback Removal & Fail-Closed Invitation Code Checks ---"
orig_invite = ENV['INVITATION_CODE']
begin
  ENV.delete('INVITATION_CODE')
  u_unset = User.new(
    email: "s163_unset_#{SecureRandom.hex(4)}@example.test",
    username: "s163_unset_#{SecureRandom.hex(4)}",
    password: PASSWORD,
    password_confirmation: PASSWORD,
    invitation_code: 'try-huginn'
  )
  (assert_eq("Reject 'try-huginn' when ENV['INVITATION_CODE'] is unset", u_unset.valid?, false) ? passed += 1 : failed += 1)

  ENV['INVITATION_CODE'] = '   '
  u_blank = User.new(
    email: "s163_blank_#{SecureRandom.hex(4)}@example.test",
    username: "s163_blank_#{SecureRandom.hex(4)}",
    password: PASSWORD,
    password_confirmation: PASSWORD,
    invitation_code: 'try-huginn'
  )
  (assert_eq("Reject 'try-huginn' when ENV['INVITATION_CODE'] is blank", u_blank.valid?, false) ? passed += 1 : failed += 1)

  custom_code = "dfs-invite-#{SecureRandom.hex(6)}"
  ENV['INVITATION_CODE'] = custom_code
  u_wrong = User.new(
    email: "s163_wrong_#{SecureRandom.hex(4)}@example.test",
    username: "s163_wrong_#{SecureRandom.hex(4)}",
    password: PASSWORD,
    password_confirmation: PASSWORD,
    invitation_code: 'try-huginn'
  )
  (assert_eq("Reject 'try-huginn' when custom ENV['INVITATION_CODE'] is set", u_wrong.valid?, false) ? passed += 1 : failed += 1)

  u_valid = User.new(
    email: "s163_valid_#{SecureRandom.hex(4)}@example.test",
    username: "s163_valid_#{SecureRandom.hex(4)}",
    password: PASSWORD,
    password_confirmation: PASSWORD,
    invitation_code: custom_code
  )
  (assert_eq("Accept matching non-blank ENV['INVITATION_CODE']", u_valid.valid?, true) ? passed += 1 : failed += 1)
ensure
  if orig_invite.nil?
    ENV.delete('INVITATION_CODE')
  else
    ENV['INVITATION_CODE'] = orig_invite
  end
end

# 3. Unconfirmed sign-in blocked; test mailer queues confirmation token; confirmed sign-in allowed
puts "\n--- 3. Unconfirmed Sign-In Blocked & Confirmed Sign-In Allowed ---"
ActionMailer::Base.deliveries.clear
suffix = SecureRandom.hex(4)
new_user = User.new(
  email: "s163_flow_#{suffix}@example.test",
  username: "s163_flow_#{suffix}",
  password: PASSWORD,
  password_confirmation: PASSWORD
)
new_user.requires_no_invitation_code!
new_user.save!

(assert_eq('Newly created user has confirmed_at == nil', new_user.confirmed_at, nil) ? passed += 1 : failed += 1)
(assert_true('Confirmation email queued via :test mailer (zero live SMTP)', ActionMailer::Base.deliveries.any? { |m| Array(m.to).include?(new_user.email) }) ? passed += 1 : failed += 1)

# Extract raw confirmation token from test mailer delivery
confirm_mail = ActionMailer::Base.deliveries.reverse.find { |m| Array(m.to).include?(new_user.email) }
raw_token = confirm_mail&.body&.decoded.to_s[/confirmation_token=([^"&\s<]+)/, 1]
(assert_true('Raw confirmation_token extracted from test delivery', raw_token.present?) ? passed += 1 : failed += 1)

# Attempt Devise sign-in while unconfirmed -> must NOT authenticate / API returns 401
sess = ActionDispatch::Integration::Session.new(Rails.application)
sess.host! 'localhost'
sess.get '/users/sign_in'
login_csrf = extract_csrf(sess.response.body)
sess.post '/users/sign_in', params: {
  user: { login: new_user.email, password: PASSWORD },
  authenticity_token: login_csrf
}
sess.get '/api/v1/revenue_os/accounts', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Unconfirmed user denied /api/v1/revenue_os/accounts with 401', sess.response.status, 401) ? passed += 1 : failed += 1)

# Confirm via User.confirm_by_token(raw_token) -> sign-in & API succeed
confirmed_user = User.confirm_by_token(raw_token)
(assert_true('User.confirm_by_token confirms user and sets confirmed_at', confirmed_user.errors.empty? && confirmed_user.confirmed?) ? passed += 1 : failed += 1)

sess2 = ActionDispatch::Integration::Session.new(Rails.application)
sess2.host! 'localhost'
sess2.get '/users/sign_in'
login_csrf2 = extract_csrf(sess2.response.body)
sess2.post '/users/sign_in', params: {
  user: { login: new_user.email, password: PASSWORD },
  authenticity_token: login_csrf2
}
(assert_true('Confirmed user Devise sign-in redirects (302/303)', [302, 303].include?(sess2.response.status)) ? passed += 1 : failed += 1)

sess2.get '/api/v1/revenue_os/accounts', headers: { 'HTTP_ACCEPT' => 'application/json' }
(assert_eq('Confirmed user accesses /api/v1/revenue_os/accounts (200)', sess2.response.status, 200) ? passed += 1 : failed += 1)

# 4. Reconfirmation flow (changing email stages unconfirmed_email until confirmed)
puts "\n--- 4. Reconfirmation & Expired Token Checks ---"
ActionMailer::Base.deliveries.clear
original_email = new_user.reload.email
next_email = "s163_reconfirm_#{suffix}@example.test"
new_user.update!(email: next_email)
new_user.reload
(assert_eq('Changing email preserves original email until confirmed', new_user.email, original_email) ? passed += 1 : failed += 1)
(assert_eq('Changing email stages new address in unconfirmed_email', new_user.unconfirmed_email, next_email) ? passed += 1 : failed += 1)

reconfirm_mail = ActionMailer::Base.deliveries.reverse.find { |m| Array(m.to).include?(next_email) }
reconfirm_token = reconfirm_mail&.body&.decoded.to_s[/confirmation_token=([^"&\s<]+)/, 1]
reconfirmed = User.confirm_by_token(reconfirm_token)
(assert_true('Confirming reconfirmation token updates email and clears unconfirmed_email', reconfirmed.errors.empty? && reconfirmed.reload.email == next_email && reconfirmed.unconfirmed_email.nil?) ? passed += 1 : failed += 1)

# 5. Expired confirmation token rejected cleanly
ActionMailer::Base.deliveries.clear
exp_user = User.new(
  email: "s163_exp_#{suffix}@example.test",
  username: "s163_exp_#{suffix}",
  password: PASSWORD,
  password_confirmation: PASSWORD
)
exp_user.requires_no_invitation_code!
exp_user.save!
exp_mail = ActionMailer::Base.deliveries.reverse.find { |m| Array(m.to).include?(exp_user.email) }
exp_token = exp_mail&.body&.decoded.to_s[/confirmation_token=([^"&\s<]+)/, 1]
exp_user.update_columns(confirmation_sent_at: 4.days.ago)

expired_result = User.confirm_by_token(exp_token)
(assert_true('Expired confirmation token (> 3.days) is rejected with errors', expired_result.errors.any? && !exp_user.reload.confirmed?) ? passed += 1 : failed += 1)

puts "\n=== RESULT: #{passed}/#{passed + failed} PASSED (#{failed} FAILED) ==="
abort("#{failed} check(s) failed") if failed > 0
