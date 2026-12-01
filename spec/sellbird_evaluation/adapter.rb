# Evaluation only. There is no Rails route, background job or external transport.
module SellbirdEvaluation
  class Rejected < StandardError; end

  class Receipt < ActiveRecord::Base
    self.table_name = 'phase2_receipts'
  end

  class Adapter
    def initialize(business:, owner:, workspace:, secret:, links:, mailbox:)
      raise Rejected unless workspace.present? && secret.present?
      @business, @owner, @workspace, @secret = business, owner, workspace, secret
      @links, @mailbox = links, mailbox
    end

    # The connection selects the workspace and key. The caller cannot supply a tenant ID.
    def receive(raw, headers, now: Time.now.to_i)
      signature = /\At=(\d{1,12}),v1=([0-9a-f]{64})\z/.match(headers['Sellbird-Signature'].to_s)
      raise Rejected unless raw.bytesize <= 65_536 && signature && (now - signature[1].to_i).abs <= 300
      mac = OpenSSL::HMAC.hexdigest('SHA256', @secret, "#{signature[1]}.#{raw}")
      raise Rejected unless ActiveSupport::SecurityUtils.secure_compare(mac, signature[2])
      event = JSON.parse(raw)
      raise Rejected unless event.fetch('api_version') == '2026-11-22' &&
        event.fetch('type') == 'reply.received' && headers['Sellbird-Event'] == event['type'] &&
        event.fetch('id').match?(/\Aevt_[a-zA-Z0-9_-]{1,100}\z/) && headers['Sellbird-Delivery'] == event['id']
      data = event.fetch('data')
      lead = linked_lead(data.dig('person', 'id'))
      lead.with_lock(requires_new: true) do
        once('event', event['id'], lead, raw) do
          # The native webhook has truncated text and no immutable mailbox message ID.
          # Only a separately corroborated, unambiguous mailbox receipt may enter Rails.
          message = @mailbox.fetch(event['id'])
          raise Rejected unless message.values_at(:person, :thread, :campaign) ==
            [data.dig('person', 'id'), data.fetch('conversation_id'), data.fetch('campaign_id')] &&
            message.fetch(:body).first(4000) == data.fetch('text') &&
            message.values_at(:mailbox, :message_id, :body).all?(&:present?)
          message_key = JSON.generate(message.values_at(:mailbox, :message_id))
          if data['needs_you'] == true && !lead.outreach_state['human_controlled']
            LeadIntelligence::Outreach.record!(lead, operation: 'takeover', channel: 'manual')
          end
          once('message', digest(message_key), lead, JSON.generate(message.values_at(:thread, :campaign, :body))) do
            # Record STOP immediately. Otherwise quarantine a pre-existing automatic
            # conversation unless a human has control, to avoid queuing a qualification reply.
            state = lead.outreach_state
            if state.dig('modes', 'email') == 'automated' && !state['human_controlled'] && !state['stopped'] &&
                !message[:body].match?(LeadIntelligence::Outreach::STOP)
              raise Rejected
            end
            LeadIntelligence::Outreach.record!(lead, operation: 'inbound', channel: 'email',
              body: message[:body], reference: "sb-#{digest(JSON.generate([@workspace, message_key]))}")
          end
        end
      end
    rescue KeyError, TypeError, NoMethodError, JSON::ParserError, ActiveRecord::RecordNotFound
      raise Rejected
    end

    # Project only approved fields. A remote pending_review/approved flag grants no rights.
    def projection(person)
      lead = linked_lead(person)
      { business: @business, person: person, stage: lead.status,
        draft_revision: digest(lead.response_draft.to_s),
        reviewed: lead.approved_at.present? && lead.approved_draft.present? && lead.approved_draft == lead.response_draft }
    end

    # Accept the draft shape returned by GET /api/conversations. Campaign membership
    # and the prior revision are supplied by the trusted local mapping / polling cursor.
    def import_draft(row, campaign:, thread:, prior_revision:)
      lead = linked_lead(row.fetch('prospect_id'))
      raise Rejected unless row.fetch('campaign_id') == campaign && row.fetch('id') == thread
      draft = row.fetch('draft')
      body = draft.fetch('body')
      raise Rejected unless body.is_a?(String) && body.present? && body.size <= 8000 && draft.fetch('id').present?
      lead.with_lock(requires_new: true) do
        revision = digest(JSON.generate([draft['id'], campaign, thread, body]))
        once('proposal', revision, lead, body) do
          raise Rejected if prior_revision != digest(lead.response_draft.to_s) ||
            lead.outreach_state.values_at('stopped', 'human_controlled', 'handoff').any?
          LeadIntelligence::Outreach.record!(lead, operation: 'edit', channel: 'email', body: body)
        end
      end
    end

    private

    def linked_lead(person)
      raise Rejected unless @owner.active_for_authentication? && @links.key?(person)
      @owner.lead_intelligence_businesses.where(active: true).find_by!(key: @business)
      LeadIntelligence::Lead.find_by!(business: @business, user: @owner, id: @links.fetch(person))
    rescue ActiveRecord::RecordNotFound
      raise Rejected
    end

    def digest(value)
      Digest::SHA256.hexdigest(value)
    end

    def once(kind, key, lead, content)
      receipt = Receipt.create_or_find_by!(workspace: @workspace, kind: kind, external_id: key) do |row|
        row.lead_id = lead.id
        row.content_hash = digest(content)
      end
      raise Rejected unless receipt.lead_id == lead.id && receipt.content_hash == digest(content)
      return :duplicate unless receipt.previously_new_record?
      yield
      :applied
    end
  end
end
