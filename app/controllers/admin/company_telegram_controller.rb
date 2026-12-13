class Admin::CompanyTelegramController < ApplicationController
  before_action :authenticate_admin!
  before_action :load_company

  Telegram = LeadIntelligence::CompanyTelegram

  def edit
    @integration = Telegram::Integration.find_by(business_id: @company.id)
  end

  def update
    operation = params[:operation]
    if %w[verify_bot verify_destination test].include?(operation)
      perform_verification(operation)
    else
      with_configuration do |integration|
        case operation
        when 'save'
          configure(integration)
        when 'add_destination'
          add_destination(integration)
        when 'remove_destination'
          integration.destinations.find(params[:destination_id]).destroy!
        when 'enable'
          raise Telegram::Denied unless integration.verified_at && integration.destinations.where.not(verified_at: nil).exists?

          integration.enabled = true
        when 'disable'
          integration.enabled = false
        when 'revoke'
          integration.assign_attributes(sealed_token: nil, enabled: false, verified_at: nil, bot_id: nil, username: nil, display_name: nil)
          integration.destinations.destroy_all
        else
          raise Telegram::Denied
        end
        integration.revision += 1
        integration.save!
        integration.audits.create!(actor_id: current_user.id, action: operation)
      end
    end
    redirect_to edit_admin_company_telegram_path(@company), notice: 'Telegram settings updated.'
  rescue Telegram::Denied, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ActiveRecord::RecordNotUnique
    redirect_to edit_admin_company_telegram_path(@company), alert: 'Telegram operation denied or could not be confirmed.'
  end

  private

  def load_company
    @company = LeadIntelligence::Business.find(params[:company_id])
  end

  def with_configuration
    @company.with_lock do
      actor = User.lock.find(current_user.id)
      raise Telegram::Denied unless @company.active? && actor.admin? && actor.active_for_authentication?

      yield Telegram::Integration.find_or_initialize_by(business_id: @company.id)
    end
  end

  def configure(integration)
    credential = params[:bot_token]
    if credential.present?
      raise Telegram::Denied unless credential.is_a?(String) && Telegram::TOKEN_FORMAT.match?(credential)

      integration.assign_attributes(sealed_token: Telegram.seal_token(integration, credential), enabled: false, verified_at: nil)
      integration.destinations.update_all(verified_at: nil) if integration.persisted?
    end
    preferences = Array(params[:preferences])
    raise Telegram::Denied unless (preferences - Telegram::EVENTS).empty?

    integration.preferences = preferences.uniq
  end

  def add_destination(integration)
    chat_id = params[:chat_id]
    kind = params[:kind]
    raise Telegram::Denied unless integration.persisted? && chat_id.is_a?(String) && chat_id.match?(/\A-?[1-9]\d{0,15}\z/) &&
      Telegram::DESTINATION_KINDS.include?(kind) && integration.destinations.count < 10

    integration.destinations.create!(chat_id: chat_id, kind: kind)
  end

  def perform_verification(operation)
    id, revision, bot_id, credential, destination = with_configuration do |integration|
      raise Telegram::Denied unless integration.persisted? && integration.sealed_token &&
        (integration.last_verification_at.nil? || integration.last_verification_at <= 30.seconds.ago)

      integration.update!(last_verification_at: Time.current)
      integration.audits.create!(actor_id: current_user.id, action: "#{operation}_requested")
      destination = integration.destinations.find(params[:destination_id]) if operation != 'verify_bot'
      [integration.id, integration.revision, integration.bot_id, Telegram.token(integration), destination]
    end

    if operation == 'test'
      authorized = with_configuration do
        Telegram.authorized_destination(@company, 'test', [id, revision], destination.id)
      end
      raise Telegram::Denied unless authorized

      token, chat_id = authorized
      Telegram.request(token, 'sendMessage', chat_id: chat_id, text: 'DFS Lead Intelligence Telegram configuration test.')
    elsif operation == 'verify_destination'
      allowed = bot_id && destination_access?(credential, bot_id, destination) do
        with_configuration do |integration|
          stop = LeadIntelligence::CommunicationGateway::Stop.lock.find_by(name: 'global')
          policy = LeadIntelligence::CommunicationGateway::Policy.lock.find_by(business: @company.key)
          integration.id == id && integration.revision == revision && integration.verified_at &&
            integration.destinations.exists?(id: destination.id) && stop&.stopped == false && !policy&.stopped?
        end
      end
      raise Telegram::Denied unless allowed
    else
      details = Telegram.request(credential, 'getMe')
      raise Telegram::Denied unless details['is_bot'] == true && details['id'].is_a?(Integer) && details['id'].positive?
    end

    with_configuration do |integration|
      raise Telegram::Denied unless integration.id == id && integration.revision == revision

      case operation
      when 'verify_bot'
        if integration.bot_id && integration.bot_id != details['id']
          integration.enabled = false
          integration.destinations.update_all(verified_at: nil)
        end
        integration.update!(bot_id: details['id'], username: details['username'].to_s.first(100),
          display_name: details['first_name'].to_s.first(100), verified_at: Time.current, revision: revision + 1)
      when 'verify_destination'
        raise Telegram::Denied unless integration.verified_at

        integration.destinations.find(destination.id).update!(verified_at: Time.current)
        integration.update!(revision: revision + 1)
      end
      integration.audits.create!(actor_id: current_user.id, action: "#{operation}_confirmed")
    end
  end

  def destination_access?(credential, bot_id, destination)
    chat_id = destination.chat_id
    chat = Telegram.request(credential, 'getChat', chat_id: chat_id)
    return false unless Telegram.matches_chat?(chat, chat_id, destination.kind)
    if destination.kind == 'private'
      return false unless block_given? && yield

      # Finding a chat does not establish that the bot can deliver to it.
      confirmation = Telegram.request(credential, 'sendMessage', chat_id: chat_id,
        text: 'DFS Lead Intelligence destination verification.', protect_content: true)
      return Telegram.matches_chat?(confirmation['chat'], chat_id, 'private') &&
        confirmation['message_id'].is_a?(Integer) && confirmation['message_id'].positive?
    end

    bot = Telegram.request(credential, 'getChatMember', chat_id: chat_id, user_id: bot_id)
    identity = bot['user']
    return false unless identity.is_a?(Hash) && Telegram.numeric_id(identity['id']) == bot_id && identity['is_bot'] == true
    return true if bot['status'] == 'creator'
    return bot['status'] == 'administrator' && bot['can_post_messages'] == true if destination.kind == 'channel'

    bot['status'] == 'administrator' ||
      (bot['status'] == 'member' && chat['permissions'].is_a?(Hash) && chat['permissions']['can_send_messages'] == true)
  end
end
