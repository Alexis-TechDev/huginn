module RevenueOS
  class Current < ActiveSupport::CurrentAttributes
    attribute :user, :account, :business
  end
end
