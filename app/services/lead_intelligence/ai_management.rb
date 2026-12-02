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
    TASKS = %w[summarize classify draft_review].freeze
    PROVIDERS = %w[ollama openai anthropic].freeze

    def initialize(actor:, business:)
      @actor, @business = actor, business
    end

    def configure!(providers: ['ollama'], models: {'ollama'=>['qwen2.5:1.5b']}, monthly_requests: 100, monthly_budget_microusd: 0)
      authorize!
      raise Denied unless providers.is_a?(Array) && (providers - PROVIDERS).empty? &&
        models.is_a?(Hash) && (models.keys - PROVIDERS).empty? && models.values.all? { |list| list.is_a?(Array) && list.all? { |m| model_name?(m) } } &&
        monthly_requests.is_a?(Integer) && monthly_requests >= 0 && monthly_budget_microusd.is_a?(Integer) && monthly_budget_microusd >= 0
      policy = Policy.create_or_find_by!(business:@business)
      policy.with_lock do
        authorize!
        policy.update!(providers:providers, models:models, monthly_requests:monthly_requests, monthly_budget_microusd:monthly_budget_microusd)
        audit(policy, 'policy_updated')
      end
      policy.id
    end

    def profile!(name:, provider: 'ollama', model: 'qwen2.5:1.5b', tasks: ['summarize'], enabled: false,
                 rank: 0, max_output_tokens: 256, estimated_microusd: 0, credential_id: nil, agent_id: nil)
      policy = authorized_policy
      policy.with_lock do
        authorize!
        raise Denied unless model_name?(name) && policy.providers.include?(provider) && Array(policy.models[provider]).include?(model) &&
          tasks.is_a?(Array) && tasks.present? && (tasks - TASKS).empty? && [true,false].include?(enabled) &&
          rank.is_a?(Integer) && rank >= 0 && max_output_tokens.is_a?(Integer) && (1..2048).cover?(max_output_tokens) &&
          estimated_microusd.is_a?(Integer) && estimated_microusd >= 0
        @actor.user_credentials.select(:id).find(credential_id) if credential_id
        if provider == 'ollama' && agent_id.nil?
          agent_id = @actor.agents.where(type:'Agents::OpenaiLlmAgent').detect do |candidate|
            candidate.options['model'] == model && candidate.options['lead_structured_ollama'].to_s == 'true' &&
              ProviderAnalysis.local_providers([candidate]).one?
          end&.id
        end
        if agent_id
          agent = @actor.agents.find(agent_id)
          raise Denied unless provider == 'ollama' && agent.is_a?(Agents::OpenaiLlmAgent) &&
            agent.options['model'] == model && ProviderAnalysis.local_providers([agent]).one? &&
            agent.options['lead_structured_ollama'].to_s == 'true'
        end
        profile = Profile.find_or_initialize_by(policy_id:policy.id,name:name)
        profile.update!(provider:provider,model:model,tasks:tasks,enabled:enabled,rank:rank,
          max_output_tokens:max_output_tokens,estimated_microusd:estimated_microusd,user_credential_id:credential_id,agent_id:agent_id)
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
      policy = authorized_policy
      digest = Digest::SHA256.hexdigest(JSON.generate([task,text,structured,knowledge]))
      request, profiles = nil, nil
      replay = policy.with_lock do
        authorize!
        request = Request.find_by(policy_id:policy.id,key:key)
        if request
          audit(policy,'replay_conflict') if request.digest != digest
          next :conflict if request.digest != digest
          next :replay
        end
        profiles = Profile.where(policy_id:policy.id,enabled:true).order(:rank,:id).select do |profile|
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
          authorize!
          policy.reload
          current = Profile.find(profile.id)
          raise Denied unless current.attributes == profile.attributes && profile.enabled? && policy.providers.include?(profile.provider) &&
            Array(policy.models[profile.provider]).include?(profile.model) && profile.tasks.include?(task)
          if profile.provider != 'ollama'
            raise Denied unless transport.instance_of?(AiProviders::MockTransport)
            raise Denied unless profile.user_credential_id &&
              @actor.user_credentials.where(id:profile.user_credential_id,mode:'text').exists?
          end
          selected = transport
          unless selected
            agent = @actor.agents.find(profile.agent_id)
            raise Denied unless profile.provider == 'ollama'
            selected = AiProviders::OllamaTransport.new(agent)
          end
          audit(policy,index.zero? ? 'selected' : 'fallback',profile)
          output, usage = AiProviders.generate(profile,task,{text:text,knowledge:knowledge},structured,selected)
          request.with_lock do
            request.update!(status:'succeeded',usage:usage.merge('provider'=>profile.provider,'model'=>profile.model),
              sealed_result:IntegrationHub.payload_cipher.encrypt_and_sign(output,purpose:"ai:#{policy.id}:#{key}"))
            audit(policy,'succeeded',profile)
          end
          return result_for(request)
        rescue Denied, ActiveRecord::RecordNotFound
          audit(policy,'provider_denied',profile)
        rescue AiProviders::Unavailable, AiProviders::InvalidOutput, Faraday::Error
          audit(policy,'provider_failed',profile)
        end
      end
      request.update!(status:'failed')
      result_for(request)
    end

    private

    def result_for(request)
      result = {status:request.status,request_id:request.id}
      if request.status == 'succeeded'
        result[:output] = IntegrationHub.payload_cipher.decrypt_and_verify(request.sealed_result,purpose:"ai:#{request.policy_id}:#{request.key}")
      end
      result
    end

    def model_name?(value)
      value.is_a?(String) && value.match?(/\A[a-zA-Z0-9_.:-]{1,150}\z/)
    end

    def authorize!
      IntegrationHub.manage!(@actor,@business)
    end

    def authorized_policy
      authorize!
      Policy.find_by!(business:@business)
    end

    def audit(policy, action, profile = nil)
      Audit.create!(policy_id:policy.id,actor_id:@actor.id,action:action,provider:profile&.provider,model:profile&.model)
    end
  end
end
