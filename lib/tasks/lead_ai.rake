namespace :lead_intelligence do
  desc 'Install lead AI profiles for USER_ID and optionally select PROVIDERS=openai,ollama'
  task configure_ai: :environment do
    user = User.find(ENV.fetch('USER_ID'))
    order = ENV.fetch('PROVIDERS', '').split(',')
    raise ArgumentError, 'Use openai and/or ollama once each' unless (order - %w[openai ollama]).empty? && order == order.uniq
    user.with_lock do
      profiles = {}
      { 'openai' => ['https://api.openai.com/v1', 'gpt-4o-mini'],
        'ollama' => ['http://host.docker.internal:11434/v1', 'llama3.2'] }.each do |key, (url, model)|
        agent = user.agents.where(type: 'Agents::OpenaiLlmAgent').find_by(name: "Lead analysis (#{key})")
        unless agent
          agent = Agents::OpenaiLlmAgent.new(user: user, name: "Lead analysis (#{key})", disabled: true)
          agent.options = agent.default_options.merge('base_url' => url, 'model' => model,
            'api_key' => key == 'ollama' || ENV['OPENAI_API_KEY'].present? ? '' : '{% credential openai_api_key %}',
            'keyless_ollama' => (key == 'ollama').to_s, 'response_format' => 'json_object',
            'request_timeout' => '20', 'lead_retry_limit' => 1, 'disable_redirect_follow' => 'true')
          agent.save!
        end
        profiles[key] = agent.id
      end
      if order == ['ollama']
        local = user.agents.find(profiles.fetch('ollama'))
        local.update!(disabled: true, schedule: 'never', options: local.options.merge(
          'base_url' => 'http://host.docker.internal:11434/v1', 'model' => 'qwen2.5:1.5b',
          'keyless_ollama' => 'true', 'api_key' => '', 'response_format' => 'json_object',
          'request_timeout' => '120', 'temperature' => '0', 'max_tokens' => '320',
          'lead_retry_limit' => 0, 'disable_redirect_follow' => 'true', 'lead_structured_ollama' => 'true'
        ))
        paid = user.agents.find(profiles.fetch('openai'))
        paid.update!(disabled: true, schedule: 'never')
      end
      if ENV.key?('PROVIDERS')
        user.agents.where(type: 'Agents::LeadDiscoveryAgent').each do |receiver|
          receiver.update!(options: receiver.options.merge('provider_agent_ids' => profiles.values_at(*order)))
        end
      end
      puts "Provider profiles #{profiles.inspect}. Selected order: #{ENV.fetch('PROVIDERS', 'unchanged')}"
    end
  end
end
