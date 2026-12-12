abort 'isolated PostgreSQL checks only' unless
  ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks' &&
    ActiveRecord::Base.connection_db_config.adapter == 'postgresql'

# Pause after legacy visibility preflight, before the action acquires any write locks.
module PendingCrmEdit
  private

  def workspace
    super
    if (barrier = Thread.current[:pending_crm_edit])
      ready, resume = barrier
      ready << true
      resume.pop(timeout: 15) or raise 'Timed out waiting for fixture change'
    end
  end
end
LeadIntelligenceController.prepend(PendingCrmEdit)

business = LeadIntelligence::Business.for_key('devforge')
password = SecureRandom.hex(24)
suffix = SecureRandom.hex(5)
users = []
lead = nil
begin
  %w[editor owner].each do |role|
    name = "phase4b21_#{role}_#{suffix}"
    users << User.create!(username: name, email: "#{name}@example.test", password: password,
      invitation_code: User::INVITATION_CODES.first)
  end
  editor, owner = users
  membership = business.memberships.find_or_create_by!(user: editor) { |row| row.role = 'admin' }
  lead = owner.lead_intelligence_leads.create!(business: business.key, title: 'Pending edit fixture',
    source: 'Synthetic', source_url: 'https://example.test/fixture', content: 'Synthetic evidence',
    priority: 'warm', score: 65, status: 'new', fingerprint: suffix, outreach_state: { 'reviewer_id' => editor.id })
  %w[note outreach].product(%w[revocation downgrade reassignment]).each do |operation, change|
    membership = business.memberships.find_or_initialize_by(user: editor)
    membership.update!(role: 'admin')
    lead.update!(outreach_state: { 'reviewer_id' => editor.id })
    path = "/lead_intelligence/#{lead.id}?business=#{business.key}"
    version = lead.crm_version
    ready = Queue.new
    resume = Queue.new
    request = Thread.new do
      Rails.application.executor.wrap do
        browser = ActionDispatch::Integration::Session.new(Rails.application)
        browser.host! 'localhost:3000'
        browser.get('/users/sign_in')
        token = Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
        browser.post('/users/sign_in', params: { authenticity_token: token, user: { login: editor.username, password: password } })
        browser.get(path)
        raise 'Expected the initial legacy form to be available' unless browser.response.ok?

        token = Nokogiri::HTML(browser.response.body).at_css('meta[name="csrf-token"]')['content']
        Thread.current[:pending_crm_edit] = [ready, resume]
        if operation == 'outreach'
          browser.post("/lead_intelligence/#{lead.id}/outreach?business=#{business.key}",
            params: { authenticity_token: token, conversation: { version: version, operation: 'edit', channel: 'manual', body: 'Do not persist' } })
        else
          browser.patch(path, params: { authenticity_token: token, lead: { version: version, note: 'Do not persist' } })
        end
        browser.response.status
      end
    end
    begin
      raise 'Request did not reach the write boundary' unless ready.pop(timeout: 15)

      case change
      when 'revocation' then membership.destroy!
      when 'downgrade' then membership.update!(role: 'member')
      when 'reassignment' then lead.update!(outreach_state: { 'reviewer_id' => owner.id })
      end
    ensure
      resume << true
      request.join
    end
    raise "FAIL pending #{operation} after #{change} (HTTP #{request.value})" unless request.value == 404 &&
      lead.reload.review_notes.empty? && lead.response_draft.blank? && !lead.conversation_entries.exists?

    puts "PASS pending #{operation} denied after #{change}"
  end
ensure
  lead&.conversation_entries&.delete_all
  lead&.destroy!
  users.each(&:destroy!)
end
