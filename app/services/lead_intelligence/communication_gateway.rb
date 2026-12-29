module LeadIntelligence
  class CommunicationGateway
    class Denied < ArgumentError; end
    class Conflict < ArgumentError; end
    class Policy < ActiveRecord::Base
      self.table_name = 'communication_policies'
    end
    class Stop < ActiveRecord::Base
      self.table_name = 'communication_stops'
    end
    class Intent < ActiveRecord::Base
      self.table_name = 'communication_intents'
    end
    class Outbox < ActiveRecord::Base
      self.table_name = 'communication_outbox'
    end
    class Audit < ActiveRecord::Base
      self.table_name = 'communication_audits'
      def readonly?; persisted?; end
    end
    class MockDelivery
      attr_reader :calls
      def initialize(timeout: false)
        @timeout, @calls = timeout, []
      end
      def deliver(envelope, key:)
        @calls << {envelope: envelope, key: key}
        raise Timeout::Error if @timeout
        "mock-#{Digest::SHA256.hexdigest(key).first(24)}"
      end
    end

    def self.authorize!(actor, business)
      IntegrationHub.manage!(actor, business)
    rescue IntegrationHub::Denied
      Audit.create!(actor_id:actor.id, business:business, action:'policy_denied', reason:'membership')
      raise Denied, 'Business manager permission required'
    end

    def self.audit(action, actor: nil, intent: nil, business: nil, reason: nil)
      Audit.create!(action:action,actor_id:actor&.id,intent_id:intent&.id,business:business || intent&.business,reason:reason)
    end

    # Generic Huginn email agents remain useful for owner notifications, but
    # their event-driven recipient option must not become a prospect-send bypass.
    def self.internal_email!(actor_id:, recipient:)
      actor = User.find_by(id:actor_id)
      addresses = Mail::AddressList.new(recipient.to_s).addresses.map(&:address)
      return if actor&.active_for_authentication? && addresses == [actor.email]
      audit('policy_denied',actor:actor,reason:'generic_external_email')
      raise Denied, 'Generic email agents may notify only their active owner; prospect delivery requires the gateway'
    end

    def self.configure!(actor:, business:, enabled: false, stopped: true, autonomy: 'manual', channels: ['email'])
      authorize!(actor,business)
      raise Denied unless %w[manual semi_autonomous bounded_autonomous].include?(autonomy) &&
        [true,false].include?(enabled) && [true,false].include?(stopped) && (!enabled || autonomy == 'manual') &&
        channels.is_a?(Array) && (channels - ['email']).empty?
      # Serialize first-time policy creation with delivery checks that see no policy row.
      Stop.find_by!(name:'global').with_lock do
        policy = Policy.create_or_find_by!(business:business)
        policy.with_lock do
          policy.update!(enabled:enabled,stopped:stopped,autonomy:autonomy,channels:channels)
          cancel_scope!(Intent.where(business:business),actor:actor,reason:'policy_changed')
          audit('policy_configured',actor:actor,business:business)
        end
      end
    end

    def self.global_stop!(actor:, stopped:)
      raise Denied unless actor.admin? && actor.active_for_authentication? && [true,false].include?(stopped)
      stop = Stop.find_by!(name:'global')
      stop.with_lock do
        stop.update!(stopped:stopped)
        cancel_scope!(Intent.all,actor:actor,reason:'global_stop') if stopped
        audit(stopped ? 'global_stopped' : 'global_released',actor:actor)
      end
    end

    def self.envelope(recipient:, channel: 'email', subject:, content:, attachments: [])
      raise Denied, 'Invalid message envelope' unless channel == 'email' && recipient.is_a?(String) &&
        recipient.match?(URI::MailTo::EMAIL_REGEXP) && !recipient.match?(/[\r\n]/) &&
        subject.is_a?(String) && subject.bytesize <= 500 && !subject.match?(/[\r\n]/) &&
        content.is_a?(String) && content.present? && content.bytesize <= 32_768 &&
        attachments.is_a?(Array) && attachments.size <= 10 && attachments.all? { |a|
          a.is_a?(Hash) && a.keys.sort == %w[name reference sha256] &&
            a.values.all? { |v| v.is_a?(String) && v.bytesize.between?(1,500) } && a['sha256'].match?(/\A[0-9a-f]{64}\z/)
        }
      {'recipient'=>recipient,'channel'=>channel,'subject'=>subject,'content'=>content,
        'attachments'=>attachments.map { |a| a.slice('name','reference','sha256') }}
    end

    def self.propose!(actor:, business:, lead_id:, key:, **fields)
      authorize!(actor,business)
      raise Denied unless key.is_a?(String) && key.match?(/\A[a-zA-Z0-9_.:-]{1,150}\z/)
      payload = envelope(**fields)
      lead = Lead.find_by!(id:lead_id,business:business)
      lead.with_lock do
        digest = Digest::SHA256.hexdigest(payload.to_json)
        existing = Intent.find_by(business:business,operation_key:key)
        if existing
          raise Conflict, 'Operation key already binds different content' unless existing.digest == digest && existing.lead_id == lead.id
          return existing
        end
        intent = Intent.create!(business:business,lead_id:lead.id,owner_id:lead.user_id,creator_id:actor.id,
          operation_key:key,digest:digest,sealed_envelope:seal(payload,business,key))
        audit('proposed',actor:actor,intent:intent)
        intent
      end
    end

    def self.revise!(actor:, business:, id:, **fields)
      authorize!(actor,business)
      payload = envelope(**fields)
      intent = Intent.find_by!(id:id,business:business)
      Lead.find(intent.lead_id).with_lock do
        intent.with_lock do
          raise Denied if %w[succeeded uncertain].include?(intent.status) || Outbox.where(intent_id:id,status:'claimed').exists?
          cancel_scope!(Intent.where(id:id),actor:actor,reason:'revision')
          intent.reload.update!(revision:intent.revision+1,digest:Digest::SHA256.hexdigest(payload.to_json),
            sealed_envelope:seal(payload,business,intent.operation_key),status:'draft',approval_digest:nil,approver_id:nil,approved_at:nil)
          audit('revised',actor:actor,intent:intent)
        end
      end
      intent
    end

    def self.approve!(actor:, business:, id:, digest:, revision:)
      authorize!(actor,business)
      intent = Intent.find_by!(id:id,business:business)
      Lead.find(intent.lead_id).with_lock do
        intent.with_lock do
          raise Conflict, 'Review the current revision' unless intent.digest == digest && intent.revision == revision
          return intent if intent.status == 'queued'
          raise Denied unless intent.status == 'draft'
          intent.update!(status:'queued',approval_digest:digest,approver_id:actor.id,approved_at:Time.current)
          Outbox.create!(intent_id:id,revision:revision)
          audit('approved',actor:actor,intent:intent)
        end
      end
      intent
    end

    def self.cancel_scope!(scope, actor: nil, reason:)
      scope.where(status:%w[draft queued]).find_each do |intent|
        intent.with_lock do
          next unless %w[draft queued].include?(intent.status)
          Outbox.where(intent_id:intent.id,status:'pending').update_all(status:'canceled',reason:reason,updated_at:Time.current)
          intent.update!(status:'canceled',approval_digest:nil,approver_id:nil,approved_at:nil)
          audit('canceled',actor:actor,intent:intent,reason:reason)
        end
      end
    end

    def self.cancel!(actor:, business:, id:)
      authorize!(actor,business)
      intent = Intent.find_by!(id:id,business:business)
      Lead.find(intent.lead_id).with_lock do
        cancel_scope!(Intent.where(id:id),actor:actor,reason:'reviewer_canceled')
      end
    end

    def self.payload(intent)
      IntegrationHub.payload_cipher.decrypt_and_verify(intent.sealed_envelope,purpose:"communication:#{intent.business}:#{intent.operation_key}")
    end
    def self.seal(value,business,key)
      IntegrationHub.payload_cipher.encrypt_and_sign(value,purpose:"communication:#{business}:#{key}")
    end

    # No SMTP/API credential or external transport is accepted by this boundary.
    def self.dispatch!(id:, actor:, transport: nil)
      box = Outbox.find(id)
      intent = Intent.find(box.intent_id)
      authorize!(actor,intent.business)
      unless transport.instance_of?(MockDelivery)
        audit('policy_denied',actor:actor,intent:intent,reason:'external_delivery_disabled')
        return 'disabled'
      end
      raise Denied, 'Dispatch must run outside a caller transaction' if ActiveRecord::Base.connection.transaction_open?
      claimed = intent.with_lock do
        box.with_lock do
          next false unless box.status == 'pending'
          box.update!(status:'claimed',attempts:1)
          audit('claimed',actor:actor,intent:intent)
          true
        end
      end
      return box.reload.status unless claimed
      # Claim commits first. A crash thereafter is uncertain and is never resent.
      Stop.find_by!(name:'global').with_lock do
        policy = Policy.find_by(business:intent.business)
        unless policy
          intent.with_lock do
            box.with_lock do
              return box.status unless box.status == 'claimed'
              box.update!(status:'canceled',reason:'policy_missing')
              intent.update!(status:'canceled')
              audit('policy_denied',actor:actor,intent:intent,reason:'policy_missing')
              return 'canceled'
            end
          end
        end
        policy.with_lock do
          Lead.find(intent.lead_id).with_lock do |_unused|
            lead = Lead.find(intent.lead_id)
            intent.with_lock do
              box.with_lock do
                return box.status unless box.status == 'claimed'
                data = payload(intent)
                unless allowed?(actor, policy, intent, lead, data, box)
                  box.update!(status:'canceled',reason:'dispatch_policy')
                  intent.update!(status:'canceled')
                  audit('policy_denied',actor:actor,intent:intent,reason:'dispatch_policy')
                  return 'canceled'
                end
                begin
                  receipt = transport.deliver(data,key:"dfs:#{intent.business}:#{intent.id}:#{box.revision}")
                  raise Denied unless receipt.is_a?(String) && receipt.match?(/\Amock-[a-f0-9]{24}\z/)
                  box.update!(status:'succeeded',receipt:receipt)
                  intent.update!(status:'succeeded')
                  audit('dispatched',actor:actor,intent:intent)
                rescue StandardError
                  box.update!(status:'uncertain',reason:'transport_unconfirmed')
                  intent.update!(status:'uncertain')
                  audit('uncertain',actor:actor,intent:intent)
                end
              end
            end
          end
        end
      end
      box.reload.status
    end

    def self.allowed?(actor,policy,intent,lead,data,box)
      authorize!(User.find(actor.id),intent.business)
      authorize!(User.find(intent.approver_id),intent.business) if intent.approver_id
      state = lead.outreach_state
      evidence = lead.conversation_entries.find_by(id:state['email_invitation'],kind:'inbound')
      !Stop.find_by!(name:'global').stopped && policy.enabled && !policy.stopped && policy.autonomy == 'manual' &&
        policy.channels.include?(data['channel']) && intent.status == 'queued' && intent.approver_id.present? &&
        intent.approval_digest == intent.digest && Digest::SHA256.hexdigest(data.to_json) == intent.digest &&
        box.revision == intent.revision && lead.business == intent.business && lead.user_id == intent.owner_id &&
        lead.user.active_for_authentication? && lead.user.lead_intelligence_businesses.where(key:lead.business,active:true).exists? &&
        !state['stopped'] && !state['human_controlled'] && !state['handoff'] &&
        state.dig('modes','email') != 'draft_only' &&
        !Array(state['suppressed_channels']).include?(data['channel']) && !ApprovedEmail.suppressed?(lead) &&
        state['email'] == data['recipient'] && evidence &&
        evidence.body.match?(/\A(?:please )?email me at #{Regexp.escape(data['recipient'])}[.!]?\z/i)
    rescue Denied, ActiveRecord::RecordNotFound
      false
    end

    def self.reconcile!(actor:, business:, id:, outcome:, receipt:)
      authorize!(actor,business)
      box = Outbox.find(id)
      intent = Intent.find_by!(id:box.intent_id,business:business)
      raise Denied unless %w[succeeded canceled].include?(outcome) && receipt.is_a?(String) && receipt.match?(/\Amock-[a-f0-9]{24}\z/)
      Stop.find_by!(name:'global').with_lock do
        intent.with_lock do
          box.with_lock do
            raise Denied unless %w[claimed uncertain].include?(box.status)
            box.update!(status:outcome,receipt:receipt,reason:'reviewed_mock_receipt')
            intent.update!(status:outcome)
            audit('reconciled',actor:actor,intent:intent)
          end
        end
      end
    end
  end
end
