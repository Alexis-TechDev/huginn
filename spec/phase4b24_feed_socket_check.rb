# Run in disposable Rails. All actual sockets connect to loopback.
require 'socket'
require 'openssl'
require 'timeout'

abort 'Disposable Rails required' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
scanner = LeadIntelligence::FeedScanner
host = 'pinned-feed.example.test'
target_ip = '127.0.0.2'
key = OpenSSL::PKey::RSA.new(2048)
cert = OpenSSL::X509::Certificate.new
cert.version = 2
cert.serial = 1
cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=#{host}")
cert.public_key = key.public_key
cert.not_before = Time.now - 60
cert.not_after = Time.now + 3600
cert.add_extension(OpenSSL::X509::ExtensionFactory.new.create_extension('subjectAltName', "DNS:#{host}"))
cert.sign(key, OpenSSL::Digest::SHA256.new)
OpenSSL::SSL::SSLContext::DEFAULT_CERT_STORE.add_cert(cert)

# Substitute only DNS and the public-address predicate for this isolated fixture.
# The real Net::HTTP client, proxy negotiation and TLS verification execute.
Resolv.define_singleton_method(:getaddresses) { |*| [target_ip] }
scanner.define_singleton_method(:public_address?) { |address| address.to_s == target_ip }

[host, 'wrong-name.example.test'].each do |hostname|
  tcp = TCPServer.new(target_ip, 0)
  proxy = TCPServer.new('127.0.0.1', 0)
  port = tcp.addr[1]
  context = OpenSSL::SSL::SSLContext.new
  context.key = key
  context.cert = cert
  peer_names = Queue.new
  context.servername_cb = proc { |_socket, name| peer_names << name; nil }
  origin = Thread.new do
    socket = OpenSSL::SSL::SSLServer.new(tcp, context).accept
    while (line = socket.gets) && line != "\r\n"; end
    socket.write("HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\n<rss/>")
  rescue OpenSSL::SSL::SSLError
    raise if hostname == host
  ensure
    socket&.close
  end
  tunnel = Thread.new do
    client = proxy.accept
    authority = client.gets
    raise "Unexpected CONNECT authority" unless authority == "CONNECT #{target_ip}:#{port} HTTP/1.1\r\n"
    while (line = client.gets) && line != "\r\n"; end
    upstream = TCPSocket.new(target_ip, port)
    raise 'Wrong proxy peer' unless upstream.peeraddr[3] == target_ip
    client.write("HTTP/1.1 200 Connection Established\r\n\r\n")
    forward = Thread.new { IO.copy_stream(client, upstream) rescue nil }
    IO.copy_stream(upstream, client)
  ensure
    client&.close
    upstream&.close
    forward&.join
  end
  ENV['OUTBOUND_PROXY'] = "http://127.0.0.1:#{proxy.addr[1]}"
  begin
    body = scanner.fetch(URI("https://#{hostname}:#{port}/feed"))
    raise 'Wrong hostname accepted' unless hostname == host && body == '<rss/>'
  rescue OpenSSL::SSL::SSLError
    raise if hostname == host
  ensure
    Timeout.timeout(5) { origin.value; tunnel.value }
    tcp.close
    proxy.close
  end
  raise 'TLS did not use original hostname' unless peer_names.pop(timeout: 1) == hostname
end
puts 'PASS real CONNECT pins the validated IP and TLS accepts only the original certified hostname'
