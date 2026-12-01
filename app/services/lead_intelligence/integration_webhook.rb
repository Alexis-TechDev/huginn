module LeadIntelligence
  # Rack endpoint so authentication happens on bounded wire bytes before Rails parameter parsing.
  class IntegrationWebhook
    def self.call(env)
      unless env.fetch('CONTENT_TYPE', '').split(';').first == 'application/json'
        return [415, {}, []]
      end
      raw = env.fetch('rack.input').read(65_537).to_s
      return [413, {}, []] if raw.bytesize > 65_536
      headers = %w[Signature Event Delivery].to_h do |name|
        ["Sellbird-#{name}", env["HTTP_SELLBIRD_#{name.upcase}"]]
      end
      id = env.fetch('action_dispatch.request.path_parameters').fetch(:public_id)
      result = IntegrationHub.receive!(public_id: id, raw: raw, headers: headers)
      [result == :conflict ? 409 : 202, {}, []]
    rescue ActiveRecord::RecordNotFound, IntegrationHub::Denied
      [403, {}, []]
    rescue IntegrationHub::InvalidEvent
      [400, {}, []]
    end
  end
end
