db = ActiveRecord::Base.connection_db_config
abort 'Disposable PostgreSQL required' unless db.database == 'dfs1b_checks' && db.adapter == 'postgresql'

suffix = ENV.fetch('DFS_GEO_FIXTURE')
abort 'Invalid fixture key' unless suffix.match?(/\A[0-9a-f]{16}\z/)
username = "geo_browser_#{suffix}"
email = "#{username}@example.test"
business_key = "client_#{suffix}"

ActiveRecord::Base.transaction do
  if ENV['DFS_GEO_ACTION'] == 'cleanup'
    user = User.find_by(username: username, email: email)
    business = user&.lead_intelligence_businesses&.find_by(key: business_key)
    business&.destroy!
    user&.destroy!
  else
    user = User.create!(username: username, email: email, password: ENV.fetch('DFS_GEO_PASSWORD'),
      invitation_code: User::INVITATION_CODES.first)
    company = LeadIntelligence::Business.create!(key: business_key, name: 'Browser geography fixture', category: 'Synthetic',
      search_keywords: 'fixture')
    company.memberships.create!(user: user, role: 'owner')
  end
end
