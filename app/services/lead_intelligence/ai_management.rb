module LeadIntelligence
  class AiManagement
    class Denied < StandardError; end
    class ReplayConflict < StandardError; end
    class Policy < ActiveRecord::Base
      self.table_name = 'ai_business_policies'
    end
    class Profile < ActiveRecord::Base
      self.table_name = 'ai_model_profiles'
    end
    class Request < ActiveRecord::Base
      self.table_name = 'ai_generation_requests'
    end
    class Audit < ActiveRecord::Base
      self.table_name = 'ai_provider_audits'
      def readonly?
        persisted?
      end
    end
    class ProviderGrant < ActiveRecord::Base
      self.table_name = 'ai_provider_grants'
    end
    TASKS = %w[summarize classify draft_review].freeze
    PROVIDERS = %w[ollama openai anthropic].freeze

    def initialize(actor:, business:)
      @actor, @business = actor, business
    end

    def self.grant_provider!(actor:, business:, provider:, model:, agent_id: nil, credential_id: nil, revoke: false)
      Policy.transaction do
        raise Denied unless Business.lock.find_by(key: business, active: true)

        account = User.lock.find(actor.id)
        raise Denied unless account.admin? && account.active_for_authentication?

        policy = Policy.lock.find_by!(business: business)
        raise Denied unless revoke || (policy.providers.include?(provider) && Array(policy.models[provider]).include?(model))

        grant = ProviderGrant.find_or_initialize_by(policy_id: policy.id, provider: provider, model: model,
          agent_id: agent_id, user_credential_id: credential_id)
        if revoke
          grant.destroy! if grant.persisted?
        elsif provider == 'ollama' && !credential_id
          agent = account.agents.find(agent_id)
          raise Denied unless agent.is_a?(Agents::OpenaiLlmAgent) && agent.options['model'] == model &&
            agent.options['lead_structured_ollama'].to_s == 'true' && ProviderAnalysis.local_providers([agent]).one?

          grant.update!(granted_by_id: account.id, configuration_digest: agent_digest(agent))
        elsif %w[openai anthropic].include?(provider) && !agent_id
          account.user_credentials.where(mode: 'text').select(:id).find(credential_id)
          grant.update!(granted_by_id: account.id)
        else
          raise Denied
        end
        Audit.create!(policy_id: policy.id, actor_id: account.id, provider: provider, model: model,
          action: revoke ? 'provider_revoked' : 'provider_granted')
        grant.id
      end
    end

    def self.agent_digest(agent)
      Digest::SHA256.hexdigest(agent.options.to_json)
    end

    def configure!(providers: ['ollama'], models: {'ollama'=>['qwen2.5:1.5b']}, monthly_requests: 100, monthly_budget_microusd: 0)
      raise Denied unless providers.is_a?(Array) && (providers - PROVIDERS).empty? &&
        models.is_a?(Hash) && (models.keys - PROVIDERS).empty? && models.values.all? { |list| list.is_a?(Array) && list.all? { |m| model_name?(m) } } &&
        monthly_requests.is_a?(Integer) && monthly_requests >= 0 && monthly_budget_microusd.is_a?(Integer) && monthly_budget_microusd >= 0
      Policy.transaction do
        raise Denied unless Business.lock.find_by(key: @business, active: true)
        actor = User.lock.find(@actor.id)
        raise Denied unless actor.admin? && actor.active_for_authentication?

        policy = Policy.lock.find_or_create_by!(business: @business)
        policy.update!(providers:providers, models:models, monthly_requests:monthly_requests, monthly_budget_microusd:monthly_budget_microusd)
        audit(policy, 'policy_updated')
        policy.id
      end
    end

    def profile!(name:, provider: 'ollama', model: 'qwen2.5:1.5b', tasks: ['summarize'], enabled: false,
                 rank: 0, max_output_tokens: 256, estimated_microusd: 0, credential_id: nil, agent_id: nil)
      Policy.transaction do
        lock_manager!
        policy = Policy.lock.find_by!(business: @business)
        raise Denied unless model_name?(name) && policy.providers.include?(provider) && Array(policy.models[provider]).include?(model) &&
          tasks.is_a?(Array) && tasks.present? && (tasks - TASKS).empty? && [true,false].include?(enabled) &&
          rank.is_a?(Integer) && rank >= 0 && max_output_tokens.is_a?(Integer) && (1..2048).cover?(max_output_tokens) &&
          estimated_microusd.is_a?(Integer) && estimated_microusd >= 0
        profile = Profile.find_or_initialize_by(policy_id:policy.id,name:name)
        profile.assign_attributes(provider:provider,model:model,tasks:tasks,enabled:enabled,rank:rank,
          max_output_tokens:max_output_tokens,estimated_microusd:estimated_microusd,user_credential_id:credential_id,agent_id:agent_id)
        provider_binding!(profile) if enabled || credential_id || agent_id
        profile.save!
        audit(policy,'profile_updated',profile)
        profile.id
      end
    end

    # Knowledge is passed as untrusted cited context. Retrieval has no tool access here.
    def generate!(key:, task:, text:, structured: true, knowledge: [], transport: nil)
      raise Denied unless model_name?(key) && TASKS.include?(task) && text.is_a?(String) && text.bytesize <= 32_768 &&
        [true,false].include?(structured) && knowledge.is_a?(Array) && knowledge.size <= 20 &&
        knowledge.all? { |item| item.is_a?(Hash) && item.keys.sort == %w[citation text] && item.values.all? { |v| v.is_a?(String) && v.bytesize <= 4000 } }
      raise Denied unless transport.nil? || transport.instance_of?(AiProviders::MockTransport)
      digest = Digest::SHA256.hexdigest(JSON.generate([task,text,structured,knowledge]))
      execute!(key: key, task: task, digest: digest) do |profile, agent|
        selected = transport || (AiProviders::OllamaTransport.new(agent) if profile.provider == 'ollama')
        raise Denied unless selected

        AiProviders.generate(profile, task, {text: text, knowledge: knowledge}, structured, selected)
      end
    end

    def probe!(profile_id:)
      execute!(key: "probe-#{SecureRandom.uuid}", task: 'summarize', digest: 'connection_probe',
        profile_id: profile_id, local_only: true) do |profile, agent|
        AiProviders.generate(profile, 'summarize', {text: 'Connection verification'}, true, AiProviders::OllamaTransport.new(agent))
      end
    end

    def analyze!(conversation, classification)
      authorize!
      policy = Policy.find_by(business: @business)
      return unless policy && Profile.exists?(policy_id: policy.id, provider: 'ollama', enabled: true)

      result = execute!(key: "qualification-#{SecureRandom.uuid}", task: 'classify', digest: 'lead_qualification',
        local_only: true, retain_result: false) do |profile, agent|
        analysis = ProviderAnalysis.call(conversation, classification, [agent], fallback: false,
          max_output_tokens: profile.max_output_tokens)
        [analysis, {}]
      end
      raise ProviderAnalysis::Unavailable if result[:status] == 'failed'

      result[:output]&.symbolize_keys
    rescue IntegrationHub::Denied, ActiveRecord::RecordNotFound
      nil
    end

    private

    def execute!(key:, task:, digest:, profile_id: nil, local_only: false, retain_result: true)
      policy, request, profiles = nil, nil, nil
      replay = Policy.transaction do
        lock_manager!
        policy = Policy.lock.find_by!(business: @business)
        request = Request.find_by(policy_id:policy.id,key:key)
        if request
          audit(policy,'replay_conflict') if request.digest != digest
          next :conflict if request.digest != digest
          next :replay
        end
        profiles = Profile.where(policy_id:policy.id,enabled:true).order(:rank,:id).select do |profile|
          (!profile_id || profile.id.to_s == profile_id.to_s) && (!local_only || profile.provider == 'ollama') &&
            profile.tasks.include?(task) && policy.providers.include?(profile.provider) && Array(policy.models[profile.provider]).include?(profile.model)
        end
        # Profiles are bounded and reserved before any transport can execute.
        profiles = profiles.first(3)
        cost = profiles.sum(&:estimated_microusd)
        requests = Request.where(policy_id:policy.id).where('created_at >= ?', Time.current.utc.beginning_of_month)
        allowed = profiles.any? && requests.where.not(status:'denied').count < policy.monthly_requests &&
          requests.sum(:reserved_microusd) + cost <= policy.monthly_budget_microusd
        request = Request.create!(policy_id:policy.id,key:key,digest:digest,status:allowed ? 'reserved' : 'denied',
          reserved_microusd:allowed ? cost : 0)
        audit(policy,allowed ? 'reserved' : 'policy_denied')
        allowed ? :new : :denied
      end
      raise ReplayConflict if replay == :conflict
      return result_for(request) unless replay == :new
      profiles.each_with_index do |profile, index|
        begin
          # Recheck current membership and policy after reservation.
          agent = Profile.uncached { current_binding!(policy, profile, task) }
          audit(policy,index.zero? ? 'selected' : 'fallback',profile)
          output, usage = yield profile, agent
          Request.transaction do
            lock_manager!
            policy.lock!
            current_binding!(policy, profile, task)
            request.lock!
            request.update!(status:'succeeded',usage:usage.merge('provider'=>profile.provider,'model'=>profile.model),
              sealed_result: retain_result ? IntegrationHub.payload_cipher.encrypt_and_sign(output,purpose:"ai:#{policy.id}:#{key}") : nil)
            audit(policy,'succeeded',profile)
          end
          return retain_result ? result_for(request) : {status: request.status, request_id: request.id, output: output}
        rescue Denied, IntegrationHub::Denied, ActiveRecord::RecordNotFound
          audit(policy,'provider_denied',profile)
        rescue AiProviders::Unavailable, AiProviders::InvalidOutput, ProviderAnalysis::Unavailable, Faraday::Error
          audit(policy,'provider_failed',profile)
        end
      end
      request.update!(status:'failed')
      result_for(request)
    end

    def current_binding!(policy, profile, task)
      authorize!
      policy.reload
      current = Profile.find(profile.id)
      raise Denied unless current.attributes == profile.attributes && profile.enabled? && policy.providers.include?(profile.provider) &&
        Array(policy.models[profile.provider]).include?(profile.model) && profile.tasks.include?(task)

      provider_binding!(profile)
    end

    def provider_binding!(profile)
      grant = ProviderGrant.find_by(policy_id: profile.policy_id, provider: profile.provider, model: profile.model,
        agent_id: profile.agent_id, user_credential_id: profile.user_credential_id)
      account = User.find_by(id: grant.granted_by_id) if grant
      raise Denied unless account&.admin? && account.active_for_authentication?

      if profile.agent_id
        agent = account.agents.find(profile.agent_id)
        raise Denied unless self.class.agent_digest(agent) == grant.configuration_digest

        agent
      else
        raise Denied unless account.user_credentials.where(id: profile.user_credential_id, mode: 'text').exists?

        nil
      end
    end

    def result_for(request)
      result = {status:request.status,request_id:request.id}
      if request.status == 'succeeded' && request.sealed_result
        result[:output] = IntegrationHub.payload_cipher.decrypt_and_verify(request.sealed_result,purpose:"ai:#{request.policy_id}:#{request.key}")
      end
      result
    end

    def model_name?(value)
      value.is_a?(String) && value.match?(/\A[a-zA-Z0-9_.:-]{1,150}\z/)
    end

    def authorize!
      IntegrationHub.manage!(User.find(@actor.id),@business)
    end

    def lock_manager!
      membership = WorkspaceLeads.membership(@actor, @business, lock: true)
      account = User.lock.find(@actor.id)
      raise IntegrationHub::Denied unless membership&.can_manage_sources? && account.active_for_authentication?
    end

    def audit(policy, action, profile = nil)
      Audit.create!(policy_id:policy.id,actor_id:@actor.id,action:action,provider:profile&.provider,model:profile&.model)
    end
  end
end
