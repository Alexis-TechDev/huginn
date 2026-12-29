module Api
  module V1
    module RevenueOS
      class AppointmentsController < BaseController
        def index
          ctx = resolve_workspace_context!
          scope = ::RevenueOS::Sales::Appointment.where(
            customer_account_id: ctx.account.id,
            business_id: ctx.business.id
          )
          scope = scope.where(status: params[:status].to_s) if params[:status].present?
          appointments = scope.order(scheduled_at: :asc, id: :asc).limit(100)

          render json: {
            appointments: appointments.map { |a| serialize_appointment(a) }
          }, status: 200
        end

        def create
          ctx = resolve_workspace_context!
          target_deal = nil
          if params[:deal_id].present?
            target_deal = ::RevenueOS::Sales::Deal.find_by!(
              id: params[:deal_id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
          end

          appointment = ActiveRecord::Base.transaction do
            created = ::RevenueOS::Sales::Appointment.create!(
              customer_account: ctx.account,
              business: ctx.business,
              deal: target_deal,
              assigned_user: current_user,
              title: params.require(:title).to_s.strip,
              appointment_type: params.require(:appointment_type).to_s,
              scheduled_at: Time.zone.parse(params.require(:scheduled_at).to_s),
              duration_minutes: (params[:duration_minutes].presence || 30).to_i,
              location_or_link: params[:location_or_link].presence&.to_s,
              status: 'scheduled'
            )

            ::RevenueOS::AuditEvent.record!(
              action: 'appointment.created',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: created,
              metadata: {
                appointment_type: created.appointment_type,
                deal_id: created.deal_id,
                scheduled_at: created.scheduled_at&.iso8601
              },
              ip_address: request.remote_ip
            )

            created
          end

          render json: { appointment: serialize_appointment(appointment) }, status: 201
        end

        def update_status
          ctx = resolve_workspace_context!
          next_status = params.require(:status).to_s

          updated = ActiveRecord::Base.transaction do
            appt = ::RevenueOS::Sales::Appointment.lock('FOR UPDATE').find_by!(
              id: params[:id],
              customer_account_id: ctx.account.id,
              business_id: ctx.business.id
            )
            appt.update!(status: next_status)

            ::RevenueOS::AuditEvent.record!(
              action: 'appointment.status_updated',
              actor: current_user,
              account: ctx.account,
              business: ctx.business,
              target: appt,
              metadata: { status: appt.status },
              ip_address: request.remote_ip
            )

            appt
          end

          render json: { appointment: serialize_appointment(updated) }, status: 200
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

        def serialize_appointment(a)
          {
            id: a.id,
            deal_id: a.deal_id,
            assigned_user_id: a.assigned_user_id,
            title: a.title,
            appointment_type: a.appointment_type,
            scheduled_at: a.scheduled_at&.iso8601,
            duration_minutes: a.duration_minutes,
            location_or_link: a.location_or_link,
            status: a.status,
            created_at: a.created_at&.iso8601
          }
        end
      end
    end
  end
end
