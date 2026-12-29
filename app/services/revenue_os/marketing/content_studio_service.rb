module RevenueOS
  module Marketing
    class ContentStudioService
      class AuthorizationError < StandardError; end
      class AutonomyDisabledError < AuthorizationError; end
      class InvalidStateError < StandardError; end

      def self.generate_draft!(actor:, account:, business:, content_type:, channel:, topic:, campaign: nil, ip_address: nil)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account, business: business)
        raise AuthorizationError, 'Actor is not authorized for this workspace' unless ctx

        clean_topic = topic.to_s.strip
        raise ArgumentError, 'topic is required' if clean_topic.empty?

        brain_ctx = RevenueOS::Brain::ContextAssembler.build(account: ctx.account, business: ctx.business)
        raise AuthorizationError, 'Unable to assemble workspace Business Brain context' unless brain_ctx

        autonomy_level = brain_ctx.dig(:profile, :ai_autonomy_level).to_s.presence || 'A1'
        if autonomy_level == 'A0'
          raise AutonomyDisabledError, 'AI Content Studio is disabled (A0) for this workspace'
        end

        profile = brain_ctx[:profile] || {}
        approved_entries = Array(brain_ctx[:approved_entries])
        voice = profile[:brand_voice].presence || 'professional and clear'
        value_prop = profile[:value_proposition].presence || ctx.business.name

        draft_title = "[Draft #{content_type.to_s.tr('_', ' ').capitalize}] #{clean_topic}".truncate(200)
        draft_body = [
          "Channel: #{channel}",
          "Topic: #{clean_topic}",
          "Value Proposition: #{value_prop}",
          "Brand Voice: #{voice}",
          "Approved Knowledge Entries Grounded: #{approved_entries.size}",
          'Status: Draft-only simulation (human approval required before scheduling or publishing).'
        ].join("\n")

        ActiveRecord::Base.transaction do
          asset = RevenueOS::Marketing::ContentAsset.create!(
            customer_account: ctx.account,
            business: ctx.business,
            campaign: campaign,
            created_by_user: actor,
            content_type: content_type.to_s,
            channel: channel.to_s,
            title: draft_title,
            body: draft_body,
            status: 'draft',
            brain_context_snapshot: brain_ctx
          )

          RevenueOS::AuditEvent.record!(
            action: 'marketing.content_draft_created',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: asset,
            metadata: {
              content_type: asset.content_type,
              channel: asset.channel,
              grounded_entry_count: approved_entries.size
            },
            ip_address: ip_address
          )

          asset
        end
      end

      def self.approve!(actor:, asset:, ip_address: nil)
        ctx = authorize_manager!(actor: actor, asset: asset)

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Marketing::ContentAsset.lock('FOR UPDATE').find(asset.id)
          unless locked.status == 'draft'
            raise InvalidStateError, "Only draft content assets can be approved (current status: #{locked.status})"
          end

          locked.update!(
            status: 'approved',
            approved_by_user: actor,
            approved_at: Time.current
          )

          RevenueOS::AuditEvent.record!(
            action: 'marketing.content_approved',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: locked,
            metadata: {
              content_type: locked.content_type,
              channel: locked.channel
            },
            ip_address: ip_address
          )

          locked
        end
      end

      def self.schedule!(actor:, asset:, scheduled_for:, ip_address: nil)
        ctx = authorize_manager!(actor: actor, asset: asset)
        parsed_time = scheduled_for.is_a?(Time) || scheduled_for.is_a?(ActiveSupport::TimeWithZone) ? scheduled_for : Time.zone.parse(scheduled_for.to_s)
        raise ArgumentError, 'scheduled_for must be a valid datetime' unless parsed_time

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Marketing::ContentAsset.lock('FOR UPDATE').find(asset.id)
          unless locked.status == 'approved'
            raise InvalidStateError, "Only approved content assets can be scheduled (current status: #{locked.status})"
          end

          locked.update!(
            status: 'scheduled',
            scheduled_for: parsed_time
          )

          RevenueOS::AuditEvent.record!(
            action: 'marketing.content_scheduled',
            actor: actor,
            account: ctx.account,
            business: ctx.business,
            target: locked,
            metadata: {
              content_type: locked.content_type,
              channel: locked.channel,
              scheduled_for: locked.scheduled_for&.iso8601
            },
            ip_address: ip_address
          )

          locked
        end
      end

      private_class_method def self.authorize_manager!(actor:, asset:)
        raise ArgumentError, 'asset must be a persisted ContentAsset' unless asset.is_a?(RevenueOS::Marketing::ContentAsset) && asset.persisted?

        ctx = RevenueOS::TenantContext.resolve(
          user: actor,
          account: asset.customer_account,
          business: asset.business
        )
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required to approve or schedule content'
        end

        ctx
      end
    end
  end
end
