module Api
  module V1
    module RevenueOS
      class OfferingsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Sales::Offering.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.active if params[:active].to_s == 'true'
          offerings = scope.order(:name, :id).limit(100)

          render json: {
            offerings: offerings.map { |o| serialize_offering(o) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          unless ctx.account_membership.can_manage_account?
            raise ::RevenueOS::TenantContext::UnauthorizedError, 'Account owner or admin role is required to create offerings'
          end

          offering = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Sales::Offering.create!(
              customer_account: ctx.account,
              business: ctx.business,
              sku_code: params.require(:sku_code).to_s.strip,
              name: params.require(:name).to_s.strip,
              category: params.require(:category).to_s,
              currency: params[:currency].presence || 'NGN',
              unit_price_minor: params.require(:unit_price_minor).to_i,
              active: params[:active].nil? ? true : ActiveModel::Type::Boolean.new.cast(params[:active])
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'offering.created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                sku_code: created.sku_code,
                category: created.category,
                unit_price_minor: created.unit_price_minor,
                currency: created.currency
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { offering: serialize_offering(offering) }, status: 201
        end

        private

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

        def serialize_offering(o)
          {
            id: o.id,
            sku_code: o.sku_code,
            name: o.name,
            category: o.category,
            currency: o.currency,
            unit_price_minor: o.unit_price_minor,
            active: o.active,
            created_at: o.created_at&.iso8601
          }
        end
      end
    end
  end
end
