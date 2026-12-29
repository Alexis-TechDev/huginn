module Api
  module V1
    module RevenueOS
      class WhiteLabelProfilesController < BaseController
        def show
          ctx = resolve_account_context!
          profile = ::RevenueOS::Ecosystem::WhiteLabelProfile.find_by(customer_account_id: ctx.account.id)

          render json: {
            white_label_profile: profile ? serialize_profile(profile) : nil
          }, status: 200
        end

        def update
          ctx = resolve_account_context!
          unless ctx.account_membership&.can_manage_account?
            raise ::RevenueOS::Ecosystem::AgencyLinkService::AuthorizationError,
                  'Account owner or admin role is required to update white-label profile'
          end

          profile = nil
          ActiveRecord::Base.transaction do
            profile = ::RevenueOS::Ecosystem::WhiteLabelProfile.find_or_initialize_by(
              customer_account_id: ctx.account.id
            )
            profile.assign_attributes(
              brand_name: params.key?(:brand_name) ? params[:brand_name] : (profile.brand_name || ctx.account.name),
              custom_domain: params.key?(:custom_domain) ? params[:custom_domain] : profile.custom_domain,
              primary_color_hex: params.key?(:primary_color_hex) ? params[:primary_color_hex] : (profile.primary_color_hex || '#C9A227'),
              accent_color_hex: params.key?(:accent_color_hex) ? params[:accent_color_hex] : (profile.accent_color_hex || '#111111'),
              logo_url: params.key?(:logo_url) ? params[:logo_url] : profile.logo_url,
              support_email: params.key?(:support_email) ? params[:support_email] : profile.support_email,
              powered_by_visible: if params.key?(:powered_by_visible)
                                    ActiveModel::Type::Boolean.new.cast(params[:powered_by_visible]) == true
                                  else
                                    profile.new_record? ? true : profile.powered_by_visible
                                  end,
              updated_by_user: current_user
            )
            profile.save!

            ::RevenueOS::AuditEvent.record!(
              action: 'ecosystem.white_label_updated',
              actor: current_user,
              account: ctx.account,
              target: profile,
              metadata: {
                brand_name: profile.brand_name,
                custom_domain: profile.custom_domain,
                powered_by_visible: profile.powered_by_visible
              },
              ip_address: request.remote_ip
            )
          end

          render json: { white_label_profile: serialize_profile(profile) }, status: 200
        end

        private

        def serialize_profile(p)
          {
            id: p.id,
            brand_name: p.brand_name,
            custom_domain: p.custom_domain,
            primary_color_hex: p.primary_color_hex,
            accent_color_hex: p.accent_color_hex,
            logo_url: p.logo_url,
            support_email: p.support_email,
            powered_by_visible: p.powered_by_visible,
            updated_at: p.updated_at&.iso8601
          }
        end
      end
    end
  end
end
