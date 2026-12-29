# frozen_string_literal: true

namespace :revenue_os do
  namespace :cache do
    desc 'Prune expired rows from revenue_os_cache_entries (RevenueOS::Infra::PgCacheStore)'
    task prune: :environment do
      pruned = RevenueOS::Infra::PgCacheStore.new.prune_expired!
      puts "Pruned #{pruned} expired revenue_os_cache_entries row(s)"
    end
  end
end
