module Api
  module V1
    module RevenueOS
      class MarketplaceTemplatesController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = visible_templates_scope(ctx)
          scope = scope.where(category: params[:category].to_s) if params[:category].present?
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          templates = scope.order(created_at: :desc, id: :desc).limit(100)

          render json: {
            marketplace_templates: templates.map { |t| serialize_template(t) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ecosystem::AgencyLinkService::AuthorizationError,
                  'Account owner or admin role is required to create marketplace templates'
          end

          raw_payload = params[:payload]
          payload_hash = if raw_payload.is_a?(ActionController::Parameters)
                           raw_payload.to_unsafe_h
                         elsif raw_payload.is_a?(Hash)
                           raw_payload
                         else
                           {}
                         end

          template = nil
          ActiveRecord::Base.transaction do
            template = ::RevenueOS::Ecosystem::MarketplaceTemplate.create!(
              customer_account: ctx.account,
              business: ctx.business,
              created_by_user: current_user,
              slug: params.require(:slug),
              title: params.require(:title).to_s.strip,
              category: params.require(:category).to_s,
              visibility: (params[:visibility].presence || 'private').to_s,
              status: 'draft',
              description: params[:description].presence&.to_s,
              payload: payload_hash
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'ecosystem.template_created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: template,
              metadata: {
                slug: template.slug,
                category: template.category,
                visibility: template.visibility
              },
              ip_address: request.remote_ip
            )
          end

          render json: { marketplace_template: serialize_template(template) }, status: 201
        end

        def publish
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ecosystem::AgencyLinkService::AuthorizationError,
                  'Account owner or admin role is required to publish marketplace templates'
          end

          template = nil
          ActiveRecord::Base.transaction do
            locked = ::RevenueOS::Ecosystem::MarketplaceTemplate.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )

            unless locked.status == 'draft'
              raise ::RevenueOS::Ecosystem::AgencyLinkService::InvalidStateError,
                    "Only draft templates can be published (current status: #{locked.status})"
            end

            locked.update!(status: 'published', published_at: Time.current)

            ::RevenueOS::AuditEvent.record!(
              action: 'ecosystem.template_published',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: locked,
              metadata: {
                slug: locked.slug,
                category: locked.category,
                visibility: locked.visibility
              },
              ip_address: request.remote_ip
            )

            template = locked
          end

          render json: { marketplace_template: serialize_template(template) }, status: 200
        end

        def install
          ctx = resolve_workspace_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ecosystem::AgencyLinkService::AuthorizationError,
                  'Account owner or admin role is required to install marketplace templates'
          end

          template = nil
          ActiveRecord::Base.transaction do
            locked = visible_templates_scope(ctx).where(status: 'published').lock('FOR UPDATE').find(params[:id])
            locked.update!(install_count: locked.install_count + 1)

            ::RevenueOS::AuditEvent.record!(
              action: 'ecosystem.template_installed',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: locked,
              metadata: {
                slug: locked.slug,
                category: locked.category,
                install_count: locked.install_count
              },
              ip_address: request.remote_ip
            )

            template = locked
          end

          render json: {
            marketplace_template: serialize_template(template),
            installed_blueprint: template.payload.deep_dup
          }, status: 200
        end

        private

        def visible_templates_scope(ctx)
          ::RevenueOS::Ecosystem::MarketplaceTemplate.where(
            '(customer_account_id = :acct_id AND business_id = :biz_id) OR ' \
            "(customer_account_id = :acct_id AND visibility = 'account' AND status = 'published') OR " \
            "(visibility = 'marketplace' AND status = 'published')",
            acct_id: ctx.account.id,
            biz_id: ctx.business.id
          )
        end

        def resolve_workspace_context!
          ctx = ::RevenueOS::TenantContext.resolve(
            user: current_user,
            account_slug: params[:account_slug],
            business_key: params[:workspace_key]
          )
          raise ::RevenueOS::TenantContext::UnauthorizedError, 'Workspace access denied' unless ctx

          ::RevenueOS::Current.user = ctx.user
          ::RevenueOS::Current.account = ctx.account
          ::RevenueOS::Current.business = ctx.business
          ctx
        end

        def serialize_template(t)
          {
            id: t.id,
            business_id: t.business_id,
            slug: t.slug,
            title: t.title,
            category: t.category,
            visibility: t.visibility,
            status: t.status,
            description: t.description,
            payload: t.payload,
            install_count: t.install_count,
            published_at: t.published_at&.iso8601,
            created_at: t.created_at&.iso8601
          }
        end
      end
    end
  end
end
