# No socket is opened: intercept Net::HTTP#start before connection establishment.
class ProxyVerified < StandardError; end
module VerifyDfsProxy
  def start(*args, &block)
    raise 'DFS HTTP bypasses enforced proxy' unless proxy_address == 'proxy.example.test' && proxy_port == 4750 && !proxy_from_env?
    raise ProxyVerified
  end
end
Net::HTTP.prepend(VerifyDfsProxy)
ENV['OUTBOUND_PROXY'] = 'http://proxy.example.test:4750'
ENV['LEAD_TELEGRAM_BOT_TOKEN'] = 'synthetic-unused'
[
  -> { Agents::CustomerSourceAgent.new.send(:get_json,'https://graph.facebook.com/fixture') },
  -> { LeadIntelligence::Alerts.telegram('Synthetic internal alert',chat_id:'fixture') }
].each do |operation|
  begin
    operation.call
    raise 'Expected intercepted start'
  rescue ProxyVerified
    puts 'PASS custom DFS HTTP respects enforced proxy before opening a socket'
  end
end
