abort 'Disposable Rails required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
scanner = LeadIntelligence::FeedScanner
response = Net::HTTPOK.new('1.1', '200', 'OK')
response.define_singleton_method(:read_body) { |&block| block.call('<rss/>') }
seen = []
Net::HTTP.singleton_class.prepend(Module.new do
  define_method(:new) do |*args|
    super(*args).tap do |client|
      client.define_singleton_method(:start) do |&block|
        seen << self
        block.call(self)
      end
      client.define_singleton_method(:request) { |_request, &block| block.call(response) }
    end
  end
end)
uri = URI('https://fixture.example.test/feed')
Resolv.define_singleton_method(:getaddresses) { |*| ['8.8.8.8'] }
ENV['OUTBOUND_PROXY'] = 'http://fixture-proxy.example.test:3128'
raise 'Proxy configuration not preserved' unless scanner.fetch(uri) == '<rss/>' &&
  seen.sole.proxy_address == 'fixture-proxy.example.test' && seen.sole.ipaddr == '8.8.8.8' &&
  seen.sole.address == uri.hostname && seen.sole.verify_hostname && seen.sole.verify_mode == OpenSSL::SSL::VERIFY_PEER
puts 'PASS configured proxy, pinned address and original TLS hostname reach the transport boundary'

[
  ['http://fixture-proxy.example.test:3128', %w[8.8.8.8 10.0.0.1]],
  ['http://fixture-proxy.example.test:3128', ['3fff::1']],
  ['https://fixture-proxy.example.test:3128', ['8.8.8.8']],
  ['http://fixture-proxy.example.test:3128', ['2600::1']]
].each do |proxy, answers|
  ENV['OUTBOUND_PROXY'] = proxy
  Resolv.define_singleton_method(:getaddresses) { |*| answers }
  begin
    scanner.fetch(uri)
    raise 'Expected feed denial before transport'
  rescue scanner::FeedError
    raise 'Feed attempted a connection' unless seen.one?
  end
end
puts 'PASS mixed DNS, reserved IPv6 and unsupported verified proxy combinations fail closed'

ENV.delete('OUTBOUND_PROXY')
Resolv.define_singleton_method(:getaddresses) { |*| ['8.8.8.8'] }
response = Net::HTTPFound.new('1.1', '302', 'Fixture redirect')
response['location'] = 'https://redirect.example.test/feed'
begin
  scanner.fetch(uri)
  raise 'Followed a feed redirect'
rescue scanner::FeedError
  raise 'Followed a redirect or retried a feed connection' unless seen.size == 2 && seen.last.max_retries.zero?
end
response = Net::HTTPOK.new('1.1', '200', 'OK')
response.define_singleton_method(:read_body) { |&block| block.call('x' * (scanner::MAX_BYTES + 1)) }
begin
  scanner.fetch(uri)
  raise 'Accepted oversized feed'
rescue scanner::FeedError
  puts 'PASS redirects and oversized feed responses are rejected'
end

begin
  scanner.send(:parse, '<!DOCTYPE rss [<!ELEMENT rss ANY>]><rss/>')
  raise 'DTD accepted'
rescue scanner::FeedError
  puts 'PASS XML with DTD is rejected'
end
