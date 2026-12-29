module RevenueOS
  module Billing
    class InvoiceService
      class AuthorizationError < StandardError; end
      class InvalidStateError < StandardError; end

      def self.create_draft!(actor:, account:, invoice_number:, line_items:, tax_minor: 0, currency: 'NGN', due_at: nil, subscription: nil, ip_address: nil)
        ctx = authorize_manager!(actor: actor, account: account)

        items = Array(line_items)
        raise ArgumentError, 'line_items must be a non-empty array' if items.empty?

        normalized_items = items.map do |raw|
          item = raw.is_a?(ActionController::Parameters) ? raw.to_unsafe_h : raw
          raise ArgumentError, 'Each line item must be an object' unless item.is_a?(Hash)

          desc = (item['description'] || item[:description]).to_s.strip
          qty = Integer(item['quantity'] || item[:quantity] || 1)
          unit = Integer(item['unit_price_minor'] || item[:unit_price_minor])
          raise ArgumentError, 'Line item description is required' if desc.empty?
          raise ArgumentError, 'Line item quantity must be positive' if qty <= 0
          raise ArgumentError, 'Line item unit_price_minor must be non-negative' if unit < 0

          { 'description' => desc, 'quantity' => qty, 'unit_price_minor' => unit, 'line_total_minor' => qty * unit }
        end

        subtotal = normalized_items.sum { |i| i['line_total_minor'] }
        tax = Integer(tax_minor)
        raise ArgumentError, 'tax_minor must be non-negative' if tax < 0

        parsed_due = if due_at.present?
                       due_at.is_a?(Time) || due_at.is_a?(ActiveSupport::TimeWithZone) ? due_at : Time.zone.parse(due_at.to_s)
                     end

        ActiveRecord::Base.transaction do
          invoice = RevenueOS::Billing::Invoice.create!(
            customer_account: ctx.account,
            account_subscription: subscription,
            created_by_user: actor,
            invoice_number: invoice_number.to_s.strip,
            currency: currency.to_s.upcase,
            subtotal_minor: subtotal,
            tax_minor: tax,
            total_minor: subtotal + tax,
            line_items: normalized_items,
            status: 'draft',
            due_at: parsed_due
          )

          RevenueOS::AuditEvent.record!(
            action: 'billing.invoice_created',
            actor: actor,
            account: ctx.account,
            target: invoice,
            metadata: {
              invoice_number: invoice.invoice_number,
              currency: invoice.currency,
              total_minor: invoice.total_minor,
              status: invoice.status
            },
            ip_address: ip_address
          )

          invoice
        end
      end

      def self.issue!(actor:, account:, invoice:, ip_address: nil)
        ctx = authorize_manager!(actor: actor, account: account)
        raise ArgumentError, 'invoice must be a persisted Invoice' unless invoice.is_a?(RevenueOS::Billing::Invoice) && invoice.persisted?

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Billing::Invoice.lock('FOR UPDATE').find(invoice.id)
          unless locked.customer_account_id == ctx.account.id
            raise AuthorizationError, 'Invoice does not belong to this customer account'
          end

          unless locked.status == 'draft'
            raise InvalidStateError, "Only draft invoices can be issued (current status: #{locked.status})"
          end

          unless locked.total_minor > 0
            raise InvalidStateError, 'Cannot issue an invoice with total_minor <= 0'
          end

          locked.update!(status: 'issued', issued_at: Time.current)

          RevenueOS::AuditEvent.record!(
            action: 'billing.invoice_issued',
            actor: actor,
            account: ctx.account,
            target: locked,
            metadata: {
              invoice_number: locked.invoice_number,
              total_minor: locked.total_minor,
              currency: locked.currency
            },
            ip_address: ip_address
          )

          locked
        end
      end

      def self.void!(actor:, account:, invoice:, ip_address: nil)
        ctx = authorize_manager!(actor: actor, account: account)
        raise ArgumentError, 'invoice must be a persisted Invoice' unless invoice.is_a?(RevenueOS::Billing::Invoice) && invoice.persisted?

        ActiveRecord::Base.transaction do
          locked = RevenueOS::Billing::Invoice.lock('FOR UPDATE').find(invoice.id)
          unless locked.customer_account_id == ctx.account.id
            raise AuthorizationError, 'Invoice does not belong to this customer account'
          end

          unless %w[draft issued].include?(locked.status)
            raise InvalidStateError, "Cannot void invoice in status '#{locked.status}'"
          end

          locked.update!(status: 'void', voided_at: Time.current)

          RevenueOS::AuditEvent.record!(
            action: 'billing.invoice_voided',
            actor: actor,
            account: ctx.account,
            target: locked,
            metadata: { invoice_number: locked.invoice_number },
            ip_address: ip_address
          )

          locked
        end
      end

      private_class_method def self.authorize_manager!(actor:, account:)
        ctx = RevenueOS::TenantContext.resolve(user: actor, account: account)
        unless ctx&.account_membership&.can_manage_account?
          raise AuthorizationError, 'Account owner or admin role is required for billing operations'
        end

        ctx
      end
    end
  end
end
