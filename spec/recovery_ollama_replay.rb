# Run via rails runner in the isolated recovery environment.
# Substitute only the HTTP response. Locking, scoring and validation stay real.
abort 'A recovery database is required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
script = ENV.fetch('RECOVERY_CHECK')
abort 'Unexpected regression' unless %w[ollama_lead live_operations].include?(script)

module RecoveryOllamaTransport
  def openai_request(method, path, body = nil)
    raise 'Unexpected provider request' unless method == :post && path == 'chat/completions' &&
      options['model'] == 'qwen2.5:1.5b' && options['lead_structured_ollama'].to_s == 'true'
    schema = body.fetch('response_format').fetch(:json_schema).fetch(:schema)
    fields = schema.fetch(:properties).transform_values { |rule| rule.fetch(:enum).first }
    {'choices' => [{'message' => {'content' => fields.to_json}}]}
  end
end

Agents::OpenaiLlmAgent.prepend(RecoveryOllamaTransport)
load File.join(__dir__, "#{script}_docker_check.rb")
