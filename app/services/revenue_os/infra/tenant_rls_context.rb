module RevenueOS
  module Infra
    class TenantRlsContext
      GUC_NAME = 'app.current_account_id'.freeze

      def self.with_account(account)
        account_id = extract_account_id!(account)
        raise ArgumentError, 'Block is required' unless block_given?

        ActiveRecord::Base.transaction(requires_new: true) do
          conn = ActiveRecord::Base.connection
          conn.exec_query(
            'SELECT set_config($1, $2, true)',
            'TenantRlsContext Set',
            [
              ActiveRecord::Relation::QueryAttribute.new('name', GUC_NAME, ActiveRecord::Type::String.new),
              ActiveRecord::Relation::QueryAttribute.new('value', account_id.to_s, ActiveRecord::Type::String.new)
            ]
          )
          yield account_id
        end
      end

      def self.current_account_id
        row = ActiveRecord::Base.connection.exec_query(
          "SELECT nullif(current_setting($1, true), '')::bigint AS account_id",
          'TenantRlsContext Get',
          [ActiveRecord::Relation::QueryAttribute.new('name', GUC_NAME, ActiveRecord::Type::String.new)]
        ).first
        val = row && row['account_id']
        val.nil? ? nil : val.to_i
      end

      private_class_method def self.extract_account_id!(account)
        id = case account
             when RevenueOS::CustomerAccount
               raise ArgumentError, 'account must be persisted' unless account.persisted?

               account.id
             when Integer
               account
             else
               raise ArgumentError, 'account must be a persisted CustomerAccount or positive Integer ID'
             end
        raise ArgumentError, 'account_id must be a positive integer' unless id.is_a?(Integer) && id > 0

        id
      end
    end
  end
end
