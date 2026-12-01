user = User.find_by!(username: 'admin')
provider = user.agents.find_by!(name: 'Lead analysis (ollama)')
receivers = user.agents.where(type: 'Agents::LeadDiscoveryAgent')
raise 'Unexpected provider order' unless receivers.any? && receivers.all? { |agent| agent.providers.map(&:id) == [provider.id] }

puts "Configured network timeout=#{provider.openai_timeout}s"
locked = Queue.new
release = Queue.new
holder = Thread.new do
  Agent.with_advisory_lock!('dfs_ollama_inference', timeout_seconds: 0) do
    locked.push(true)
    release.pop
  end
end
begin
  Timeout.timeout(10) { locked.pop }
  raise 'Concurrent inference was accepted' unless provider.chat_completion(messages: [{role:'user', content:'Lock check'}]).nil?
  puts 'PASS a second database connection could not start inference while the lock was held.'
ensure
  release.push(true)
  holder.value
end

samples = [
  ['I need a professional website developer for my business in Port Harcourt.', 'devforge', 'DFS DevForge'],
  ['We need to buy land in Lagos.', 'properties', 'Alexis Prime Properties']
]
samples.each do |post, business, name|
  conversation = LeadIntelligence::Conversation.new(url: 'https://fixture.example.test/ollama', content: post)
  rules = LeadIntelligence::Classifier.call(conversation, businesses: [business], filters: LeadIntelligence::IntentFilters.new)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  result = LeadIntelligence::ProviderAnalysis.call(conversation, rules, [provider])
  duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  fields = result.fetch(:analysis_details)
  raise "No validated provider result after #{duration.round(2)}s" unless fields['method'] == 'provider'
  expected_location = business == 'devforge' ? 'Port Harcourt' : 'Lagos'
  raise 'Rule score or verified fields changed' unless result[:score] == rules[:score] && fields['business'] == name &&
    fields['location'] == expected_location && fields['stated_budget'].nil? && fields['priority'] == 'warm' &&
    result[:response_draft].include?(name)
  puts JSON.generate(fields.merge('suggested_response'=>result[:response_draft], 'latency_seconds'=>duration.round(2)))
end

conversation = LeadIntelligence::Conversation.new(url: 'https://fixture.example.test/invalid', content: samples.first.first)
rules = LeadIntelligence::Classifier.call(conversation, businesses: ['devforge'])
provider.define_singleton_method(:chat_completion) do |messages:, response_schema:|
  fields = response_schema.fetch(:properties).transform_values { |rule| rule.fetch(:enum).first }
  fields['stated_budget'] = 'NGN 100000'
  fields['suggested_response'] = 'Contact me at invented@example.test'
  {'choices'=>[{'message'=>{'content'=>fields.to_json}}]}
end
result = LeadIntelligence::ProviderAnalysis.call(conversation, rules, [provider])
raise 'Ungrounded output accepted' unless result[:response_draft] == rules[:response_draft] &&
  result[:score] == rules[:score] && result[:analysis_details]['method'] == 'rules'
puts 'PASS invented budget and unapproved draft rejected. Fixtures were analyzed in memory only.'
