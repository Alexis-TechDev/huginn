abort 'Use only the isolated DFS regression database' unless
  ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'

username = ENV.fetch('DFS_BROWSER_USER')
abort 'Invalid fixture username' unless /\Aphase4b1_[0-9a-f]{16}\z/.match?(username)

if ENV['DFS_BROWSER_ACTION'] == 'revoke_devforge'
  user = User.find_by!(username: username, email: "#{username}@example.test")
  LeadIntelligence::Business.for_key('devforge').memberships.find_by!(user: user).destroy!
elsif ENV['DFS_BROWSER_ACTION'] == 'cleanup'
  ActiveRecord::Base.transaction do
    if (user = User.find_by(username: username, email: "#{username}@example.test"))
      LeadIntelligence::ConversationEntry.where(lead_id: user.lead_intelligence_leads.select(:id)).delete_all
      LeadIntelligence::Lead.where(user: user).delete_all
      user.lead_intelligence_memberships.where(user_id: user.id).delete_all
      user.destroy!
    end
  end
else
  ActiveRecord::Base.transaction do
    user = User.create!(username: username, email: "#{username}@example.test",
      password: ENV.fetch('DFS_BROWSER_PASSWORD'), invitation_code: User::INVITATION_CODES.first)
    %w[devforge properties].each do |key|
      LeadIntelligence::Business.for_key(key).memberships.create!(user: user, role: 'owner')
      user.lead_intelligence_leads.create!(business: key, title: "Browser fixture #{key}",
        source: 'Synthetic smoke test', source_url: 'https://example.test/fixture',
        content: "Synthetic #{key} request", fingerprint: SecureRandom.hex(16),
        status: 'new', priority: 'warm', score: 65,
        location: "Source location #{key}", analysis_details: { 'location' => "Inferred location #{key}" })
    end
  end
end
