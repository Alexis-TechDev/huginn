module RevenueOS
  module Ecosystem
    class AgencyClientLink < ActiveRecord::Base
      self.table_name = 'revenue_os_agency_client_links'

      ACCESS_SCOPES = %w[read_only managed].freeze
      STATUSES = %w[active revoked].freeze

      belongs_to :customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :agency_business, class_name: 'LeadIntelligence::Business'
      belongs_to :client_customer_account, class_name: 'RevenueOS::CustomerAccount'
      belongs_to :client_business, class_name: 'LeadIntelligence::Business'
      belongs_to :created_by_user, class_name: 'User'
      belongs_to :revoked_by_user, class_name: 'User', optional: true

      validates :access_scope, presence: true, inclusion: { in: ACCESS_SCOPES }
      validates :status, presence: true, inclusion: { in: STATUSES }
      validates :client_business_id, uniqueness: { scope: :agency_business_id }
      validate :distinct_businesses
      validate :tenant_consistency

      private

      def distinct_businesses
        return if agency_business_id.nil? || client_business_id.nil?

        if agency_business_id == client_business_id
          errors.add(:client_business, 'cannot be the same as agency_business')
        end
      end

      def tenant_consistency
        if agency_business_id.present? && customer_account_id.present?
          target_agency = agency_business || LeadIntelligence::Business.find_by(id: agency_business_id)
          if target_agency.nil? || target_agency.customer_account_id != customer_account_id
            errors.add(:agency_business, 'must belong to the agency customer account')
          end
        end

        if client_business_id.present? && client_customer_account_id.present?
          target_client = client_business || LeadIntelligence::Business.find_by(id: client_business_id)
          if target_client.nil? || target_client.customer_account_id != client_customer_account_id
            errors.add(:client_business, 'must belong to the client customer account')
          end
        end
      end
    end
  end
end
