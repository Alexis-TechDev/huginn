namespace :lead_intelligence do
  desc 'Scan approved RSS/Atom sources for all users (run with cron or a worker)'
  task scan: :environment do
    User.find_each do |user|
      LeadIntelligence::FeedScanner.scan!(user).each do |result|
        puts "#{user.id}/#{result.source.id} #{result.source.name}: #{result.summary}#{", failed: #{result.error}" if result.error}"
      end
    end
  end
end
