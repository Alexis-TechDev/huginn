abort 'Disposable PostgreSQL required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
telegram = LeadIntelligence::CompanyTelegram
deliveries = []
synthetic_token = "202:#{SecureRandom.hex(18)}"
telegram.define_singleton_method(:request) do |credential, operation, **fields|
  case operation
  when 'getMe'
    raise telegram::Denied unless credential == synthetic_token

    {'id' => 202, 'is_bot' => true, 'first_name' => 'Fixture bot', 'username' => 'fixture_bot'}
  when 'getChat'
    {'id' => fields[:chat_id].to_i, 'type' => fields[:chat_id] == 2002 ? 'private' : 'group'}
  when 'sendMessage'
    raise 'Telegram transport ran inside a database transaction' if telegram::Integration.connection_pool.with_connection(&:transaction_open?)

    if fields[:text] == 'DFS Lead Intelligence destination verification.'
      {'chat' => {'id' => fields[:chat_id].to_s, 'type' => 'private'}, 'message_id' => 1}
    else
      deliveries << fields
    end
  else
    raise 'Unexpected Telegram operation'
  end
end
ENV.delete('DFS_COMPANY_TELEGRAM_LIVE')
ENV['LEAD_TELEGRAM_CHAT_ID'] = 'shared-fixture'
ENV['LEAD_TELEGRAM_BOT_TOKEN'] = 'synthetic-shared-credential'

stop = LeadIntelligence::CommunicationGateway::Stop.find_by!(name: 'global')
was_stopped = stop.stopped?
companies = []
begin
  user = User.create!(username: "telegram_#{SecureRandom.hex(4)}", email: "#{SecureRandom.hex(6)}@example.test",
    password: SecureRandom.hex(24), invitation_code: User::INVITATION_CODES.first)
  user.user_credentials.create!(credential_name: 'reviewer_telegram_chat_id', credential_value: 'shared-reviewer-fixture')
  2.times do |index|
    key = "client_#{SecureRandom.hex(8)}"
    company = LeadIntelligence::Business.create!(key: key, name: "Fixture #{index}", category: 'Synthetic', search_keywords: 'fixture')
    companies << company
    company.memberships.create!(user: user, role: 'owner')
  end
  stop.update!(stopped: false)

  leads = companies.map do |company|
    user.lead_intelligence_leads.create!(business: company.key, priority: 'hot', source: 'Synthetic',
      fingerprint: SecureRandom.hex(16), title: 'Private fixture title', content: 'Private fixture evidence',
      source_url: 'https://example.test/lead', next_follow_up_at: 1.day.ago,
      outreach_state: {'handoff' => true, 'consent_entry_id' => 1, 'phone' => 'private fixture field'})
  end
  configured, isolated = leads
  integration = telegram::Integration.create!(business_id: companies.first.id, enabled: true,
    verified_at: Time.current, bot_id: 101, preferences: telegram::EVENTS,
    sealed_token: telegram.seal_token(telegram::Integration.new(business_id: companies.first.id), 'synthetic-token'))
  destination = integration.destinations.create!(chat_id: 1001, kind: 'private', verified_at: Time.current)
  second = telegram::Integration.create!(business_id: companies.last.id, bot_id: 303)
  begin
    telegram::Destination.transaction(requires_new: true) do
      second.destinations.create!(chat_id: destination.chat_id, kind: 'private')
    end
    raise 'Same chat accepted for separate bots'
  rescue ActiveRecord::RecordNotUnique
    raise 'Exclusive destination ownership was lost' unless destination.reload.integration_id == integration.id
  end
  second.destroy!
  puts 'PASS exclusive chat destination enforced across different company bots'

  isolated_entry = isolated.conversation_entries.create!(kind: 'handoff', channel: 'manual', body: 'Fixture handoff', reference: SecureRandom.uuid)
  LeadIntelligence::Alerts.deliver(isolated)
  HandoffNotificationJob.perform_now(isolated_entry.id)
  raise 'Unconfigured isolation failed' unless deliveries.empty? && isolated.reload.alert_status.empty?

  followup = Agents::LeadFollowUpAgent.create!(user: user, name: 'Fixture follow-up')
  followup.check
  raise 'Reminder inherited a destination' unless deliveries.size == 1 && deliveries.first[:chat_id] == destination.chat_id
  puts 'PASS unconfigured alert, reminder and handoff never use legacy credentials'

  pending = telegram.snapshot(companies.first, 'lead_alert', reviewer_id: user.id)
  event = {lead: configured, event: 'lead_alert', snapshot: pending}
  configured.with_lock do
    raise 'Nested delivery entered authorization' if telegram.deliver(**event)
  end
  integration.update!(enabled: false)
  raise 'Disabled integration could dispatch' if telegram.deliver(**event)
  integration.update!(enabled: true)
  companies.first.update!(active: false)
  raise 'Inactive company could dispatch' if telegram.deliver(**event)
  companies.first.update!(active: true)
  removed = integration.destinations.create!(chat_id: 1002, kind: 'private', verified_at: Time.current)
  removed_snapshot = [*pending[0...-1], [removed.id]]
  removed.destroy!
  raise 'Removed destination could dispatch' if telegram.deliver(**event.merge(snapshot: removed_snapshot))
  integration.increment!(:revision)
  raise 'Outdated bot revision could dispatch' if telegram.deliver(**event)
  raise 'Denied dispatch reached transport' unless deliveries.size == 1
  puts 'PASS disables, deactivations, removed destinations and stale rotations deny unclaimed notifications'

  LeadIntelligence::Alerts.deliver(configured)
  replay = telegram.snapshot(companies.first, 'lead_alert', reviewer_id: user.id)
  raise 'A durable claim permitted a second transport call' if telegram.deliver(lead: configured, event: 'lead_alert', snapshot: replay)
  entry = configured.conversation_entries.create!(kind: 'handoff', channel: 'manual', body: 'Fixture handoff', reference: SecureRandom.uuid)
  snapshot = telegram.snapshot(companies.first, 'handoff', reviewer_id: user.id)
  2.times { HandoffNotificationJob.perform_now(entry.id, snapshot) }
  raise 'Scoped delivery incorrect' unless deliveries.size == 3 && deliveries.all? do |message|
    message[:chat_id] == destination.chat_id && !message[:text].include?('Private fixture') &&
      !message[:text].include?('private fixture field')
  end
  puts 'PASS authorized alerts, reminders and handoffs share a scoped minimal payload and handoff claim'

  composite = telegram.snapshot(companies.first, 'lead_alert', reviewer_id: user.id)
  raise 'Cross-company snapshot accepted' if telegram.deliver(lead: isolated, event: 'lead_alert', snapshot: composite)
  integration.update!(revision: integration.revision + 1)
  raise 'Stale revision accepted' if telegram.deliver(lead: configured, event: 'lead_alert', snapshot: composite)
  current = telegram.snapshot(companies.first, 'lead_alert', reviewer_id: user.id)
  companies.first.memberships.find_by!(user: user).destroy!
  raise 'Revoked member accepted' if telegram.deliver(lead: configured, event: 'lead_alert', snapshot: current)
  raise 'Unexpected transport call' unless deliveries.size == 3
  puts 'PASS cross-company snapshots, stale revisions and revoked memberships denied'
  raise 'Per-destination claim missing' unless telegram::DispatchClaim.where(delivery_key: "#{configured.id}:lead_alert:initial:#{destination.id}").exists?

  password = SecureRandom.hex(24)
  operator = User.create!(username: "operator_#{SecureRandom.hex(4)}", email: "#{SecureRandom.hex(6)}@example.test",
    password: password, admin: true, invitation_code: User::INVITATION_CODES.first)
  page = ActionDispatch::Integration::Session.new(Rails.application)
  page.host! 'localhost:3000'
  page.get('/users/sign_in')
  csrf = -> { Nokogiri::HTML(page.response.body).at_css('meta[name="csrf-token"]')['content'] }
  page.post('/users/sign_in', params: {authenticity_token: csrf.call, user: {login: operator.username, password: password}})
  target = "/admin/companies/#{companies.last.id}/telegram"
  page.get("#{target}/edit")
  raise 'Optional Telegram settings inaccessible' unless page.response.status == 200

  token = csrf.call
  patch = lambda do |operation, **options|
    page.patch(target, params: {authenticity_token: token, operation: operation}.merge(options))
    raise 'Telegram form did not redirect' unless page.response.redirect?
    page.follow_redirect!
    raise 'Saved token appeared in a response' if page.response.body.include?(synthetic_token)
    token = csrf.call
  end
  patch.call('save', bot_token: 'invalid')
  raise 'Invalid token stored' if telegram::Integration.exists?(business_id: companies.last.id)
  patch.call('save', bot_token: synthetic_token, preferences: ['lead_alert'])
  managed = telegram::Integration.find_by!(business_id: companies.last.id)
  raise 'Token was not sealed' if managed.sealed_token.include?(synthetic_token)
  patch.call('enable')
  raise 'Unverified bot was enabled' if managed.reload.enabled?
  patch.call('verify_bot')
  raise 'Fixture bot not verified' unless managed.reload.bot_id == 202
  patch.call('add_destination', chat_id: '2002', kind: 'private')
  patch.call('add_destination', chat_id: '3003', kind: 'private')
  valid, mismatched = managed.destinations.order(:id).to_a
  managed.update!(last_verification_at: 1.minute.ago)
  patch.call('verify_destination', destination_id: mismatched.id)
  raise 'Mismatched destination was verified' if mismatched.reload.verified_at
  managed.update!(last_verification_at: 1.minute.ago)
  patch.call('verify_destination', destination_id: valid.id)
  patch.call('enable')
  raise 'Verified integration was not enabled' unless managed.reload.enabled? && valid.reload.verified_at
  posted = deliveries.size
  stop.update!(stopped: true)
  managed.update!(last_verification_at: 1.minute.ago)
  patch.call('test', destination_id: valid.id)
  raise 'Administrative test bypassed global stop' unless deliveries.size == posted
  stop.update!(stopped: false)
  managed.update!(last_verification_at: 1.minute.ago)
  patch.call('test', destination_id: valid.id)
  raise 'Authorized administrative test did not send exactly once' unless deliveries.size == posted + 1 &&
    deliveries.last[:chat_id] == valid.chat_id
  patch.call('remove_destination', destination_id: destination.id)
  raise 'Cross-company destination was removed' unless destination.reload.persisted?
  puts 'PASS token is write-only, independent destination verification and cross-company administration denial'

  controller = Admin::CompanyTelegramController.new
  fixture = Struct.new(:chat_id, :kind)
  chat = {}
  member = {}
  telegram.define_singleton_method(:request) { |_, operation, **| operation == 'getChat' ? chat : member }
  [
    ['group', 'member', {'can_send_messages' => true}, {}, true],
    ['group', 'member', {'can_send_messages' => false}, {}, false],
    ['supergroup', 'left', {'can_send_messages' => true}, {}, false],
    ['channel', 'administrator', nil, {'can_post_messages' => true}, true],
    ['channel', 'administrator', nil, {'can_post_messages' => false}, false],
    ['channel', 'member', nil, {'can_post_messages' => true}, false],
    ['channel', 'creator', nil, {}, true]
  ].each do |kind, status, permissions, rights, allowed|
    chat = {'id' => '-1002002', 'type' => kind, 'permissions' => permissions}
    member = {'user' => {'id' => '202', 'is_bot' => true}, 'status' => status}.merge(rights)
    raise 'Incorrect Telegram permission decision' unless
      controller.send(:destination_access?, synthetic_token, 202, fixture.new(-1002002, kind)) == allowed
  end
  raise 'Fractional Telegram ID accepted' if telegram.matches_chat?({'id' => -1002002.0, 'type' => 'channel'}, -1002002, 'channel')
  puts 'PASS numeric IDs, group posting permissions and channel authorization'
ensure
  stop.update!(stopped: was_stopped)
  integrations = telegram::Integration.where(business_id: companies.map(&:id))
  telegram::Audit.where(integration_id: integrations.select(:id)).delete_all
  integrations.destroy_all
  if user
    fixture_leads = user.lead_intelligence_leads
    fixture_leads.ids.each do |id|
      telegram::DispatchClaim.where('delivery_key LIKE ?', "#{id}:%").delete_all
    end
    [LeadIntelligence::AlertDelivery, LeadIntelligence::Reminder, LeadIntelligence::ConversationEntry].each do |model|
      model.where(lead_id: fixture_leads.select(:id)).delete_all
    end
    fixture_leads.delete_all
    user.destroy!
  end
  companies.each(&:destroy!)
  operator&.destroy!
end
