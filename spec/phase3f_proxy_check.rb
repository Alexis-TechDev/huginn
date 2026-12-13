# No socket is opened: intercept Net::HTTP#start before connection establishment.
class ProxyVerified < StandardError; end
module VerifyDfsProxy
  def start(*args, &block)
    raise 'DFS HTTP bypasses enforced proxy' unless proxy_address == 'proxy.example.test' && proxy_port == 4750 && !proxy_from_env?
    Thread.current[:phase_proxy_intercepted] = true
    raise ProxyVerified
  end
end
Net::HTTP.prepend(VerifyDfsProxy)
ENV['OUTBOUND_PROXY'] = 'http://proxy.example.test:4750'
ENV['DFS_COMPANY_TELEGRAM_LIVE'] = 'true'
fixture_token = "42:#{'x' * 30}"
[
  -> { Agents::CustomerSourceAgent.new.send(:get_json,'https://graph.facebook.com/fixture') },
  -> { LeadIntelligence::CompanyTelegram.request(fixture_token,'sendMessage',chat_id:42,text:'Fixture') }
].each do |operation|
  begin
    operation.call
    raise 'Expected intercepted start'
  rescue ProxyVerified
    puts 'PASS custom DFS HTTP respects enforced proxy before opening a socket'
  rescue LeadIntelligence::CompanyTelegram::Denied
    raise unless Thread.current[:phase_proxy_intercepted]

    puts 'PASS company Telegram uses the enforced proxy and redacts transport failure details'
  ensure
    Thread.current[:phase_proxy_intercepted] = false
  end
end
