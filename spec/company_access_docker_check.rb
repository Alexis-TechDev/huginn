abort 'Disposable company access database required' unless ActiveRecord::Base.connection_db_config.database == 'dfs_company_access_checks'

def page_for(user, password)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! 'localhost:3000'
  browser.get('/users/sign_in')
  token = csrf_token(browser)
  browser.post('/users/sign_in', params: { authenticity_token: token, user: { login: user.username, password: password } })
  raise 'Sign-in failed' unless browser.response.redirect?
  browser
end

def csrf_token(browser)
  Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
end

path = '/admin/company_memberships'
ActiveRecord::Base.transaction do
  password = SecureRandom.hex(20)
  admin, member = %w[operator colleague].map do |name|
    User.create!(username: name, password: password, email: "#{name}@example.test",
                 admin: name == 'operator', invitation_code: User::INVITATION_CODES.first)
  end
  browser = page_for(admin, password)
  browser.get(path)
  raise 'Missing empty state' unless browser.response.body.include?('No active company profiles')
  first, second = LeadIntelligence::Business::KEYS.map do |key|
    LeadIntelligence::Business.create!(key: key, name: key.capitalize, category: 'Test')
  end
  browser.get(path)
  form = Nokogiri::HTML(browser.response.body).at_css("form[action='#{path}']")
  raise 'Company choices missing' unless form && form.css('select option').map(&:text).include?(second.name)
  token = csrf_token(browser)
  browser.post(path, params: { membership: { business: first.key, user_id: member.id, role: 'member' } })
  raise 'Grant accepted without CSRF token' unless member.lead_intelligence_memberships.empty? && !browser.response.successful?
  browser.post(path, params: { authenticity_token: token, membership: { business: first.key, user_id: 0, role: 'member' } })
  raise 'Forged user grant was not rejected' unless browser.response.redirect? && first.memberships.empty?
  submit = lambda do |business, role|
    browser.post(path, params: { authenticity_token: token, membership: { business: business, user_id: member.id, role: role } })
    raise 'Grant form did not redirect' unless browser.response.redirect?
  end
  submit.call(first.key, 'member')
  memberships = member.lead_intelligence_memberships
  raise 'First grant incorrect' unless memberships.pluck(:business_id, :role) == [[first.id, 'member']]
  submit.call(first.key, 'owner')
  raise 'Repeat grant changed role' unless memberships.sole.role == 'member'
  submit.call(second.key, 'invalid')
  raise 'Invalid role accepted' unless memberships.count == 1
  submit.call('forged', 'admin')
  second.update!(active: false)
  submit.call(second.key, 'admin')
  raise 'Invalid or inactive company accepted' unless memberships.count == 1
  second.update!(active: true)
  submit.call(second.key, 'admin')
  raise 'Company admin grant incorrect' unless memberships.find_by!(business: second).role == 'admin' && !member.reload.admin?
  other = page_for(member, password)
  other.get('/lead_intelligence')
  other_token = csrf_token(other)
  other.get(path)
  raise 'Company admin saw form' unless other.response.redirect?
  other.post(path, params: { authenticity_token: other_token, membership: { business: second.key, user_id: admin.id, role: 'owner' } })
  raise 'Company admin granted access' unless other.response.redirect? && admin.lead_intelligence_memberships.empty?
  raise ActiveRecord::Rollback
end

suffix = SecureRandom.hex(5)
password = SecureRandom.hex(20)
operator, recipient = %w[operator recipient].map do |name|
  username = "#{name}_#{suffix}"
  User.create!(username: username, email: "#{username}@example.test", password: password,
               admin: name == 'operator', invitation_code: User::INVITATION_CODES.first)
end
company = LeadIntelligence::Business.create!(key: "client_#{SecureRandom.hex(8)}", name: 'Concurrent fixture',
                                             category: 'Synthetic', search_keywords: 'fixture')
begin
  sessions = Array.new(2) { page_for(operator, password) }
  ready = Queue.new
  start = Queue.new
  requests = sessions.zip(%w[member admin]).map do |browser, role|
    browser.get(path)
    token = csrf_token(browser)
    Thread.new do
      ready << true
      start.pop
      browser.post(path, params: { authenticity_token: token, membership: { business: company.key, user_id: recipient.id, role: role } })
      browser.follow_redirect!
      browser.response.body
    end
  end
  2.times { ready.pop(timeout: 10) || raise('Concurrent request timed out') }
  2.times { start << true }
  replies = requests.map(&:value)
  membership = company.memberships.sole
  raise 'Unexpected concurrent grant outcome' unless membership.user == recipient &&
    replies.count { |reply| reply.include?("the #{membership.role} role") } == 2 &&
    replies.count { |reply| reply.include?('already has') } == 1

  pending_company = LeadIntelligence::Business.create!(key: "client_#{SecureRandom.hex(8)}", name: 'Pending grant fixture',
    category: 'Synthetic', search_keywords: 'fixture')
  Admin::CompanyMembershipsController.prepend(Module.new do
    def create
      if (barrier = Thread.current[:grant_barrier])
        ready, resume = barrier
        ready << true
        raise 'Pending grant fixture timed out' unless resume.pop(timeout: 10)
      end
      super
    end
  end)
  [operator, recipient].each do |account|
    browser = page_for(operator, password)
    browser.get(path)
    token = csrf_token(browser)
    ready, resume = Queue.new, Queue.new
    request = Thread.new do
      Rails.application.executor.wrap do
        Thread.current[:grant_barrier] = [ready, resume]
        browser.post(path, params: {authenticity_token: token, membership: {
          business: pending_company.key, user_id: recipient.id, role: 'admin'
        }})
      end
    end
    begin
      raise 'The grant did not reach the authorized controller action' unless ready.pop(timeout: 10)

      account == operator ? account.update!(admin: false) : account.deactivate!
    ensure
      resume << true
      request.value
    end
    raise 'Stale grant committed' if pending_company.memberships.exists?
    account == operator ? account.update!(admin: true) : account.activate!
  end
  puts 'PASS pending grants revalidate administrator demotion and recipient deactivation'
ensure
  pending_company&.destroy!
  company.destroy!
  recipient.destroy!
  operator.destroy!
end
puts 'Company access request checks passed'
