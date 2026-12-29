module RevenueOS
  class AccountBackfill
    Result = Data.define(:account, :attached_business_ids, :created_membership_user_ids)

    def self.attach_orphans!(owner:, account_slug:, account_name:, business_keys: nil)
      raise ArgumentError, 'owner must be a persisted User' unless owner.is_a?(User) && owner.persisted?

      slug = account_slug.to_s
      attached_business_ids = []
      created_membership_user_ids = []
      account = nil

      ActiveRecord::Base.transaction do
        account = RevenueOS::CustomerAccount.find_by(slug: slug)
        if account
          if account.owner_user_id != owner.id
            raise ArgumentError, "CustomerAccount '#{slug}' is already owned by a different user"
          end
        else
          account = RevenueOS::CustomerAccount.create!(
            slug: slug,
            name: account_name,
            owner: owner,
            status: 'active'
          )
        end

        unless RevenueOS::AccountMembership.exists?(customer_account_id: account.id, user_id: owner.id)
          RevenueOS::AccountMembership.create!(
            customer_account: account,
            user: owner,
            role: 'owner',
            status: 'active'
          )
          created_membership_user_ids << owner.id
        end

        orphan_scope = LeadIntelligence::Business.where(customer_account_id: nil).order(:id)
        if business_keys.present?
          orphan_scope = orphan_scope.where(key: Array(business_keys).map(&:to_s))
        end

        orphan_scope.lock.each do |business|
          business.update!(customer_account: account)
          attached_business_ids << business.id
        end

        member_rows = LeadIntelligence::Membership
          .where(business_id: account.businesses.select(:id))
          .order(:id)

        member_rows.each do |bm|
          next if RevenueOS::AccountMembership.exists?(customer_account_id: account.id, user_id: bm.user_id)

          RevenueOS::AccountMembership.create!(
            customer_account: account,
            user_id: bm.user_id,
            role: bm.role,
            status: 'active'
          )
          created_membership_user_ids << bm.user_id
        end
      end

      Result.new(
        account: account,
        attached_business_ids: attached_business_ids,
        created_membership_user_ids: created_membership_user_ids.uniq
      )
    end
  end
end
