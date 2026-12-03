abort 'isolated checks only' unless ActiveRecord::Base.connection_db_config.database == 'dfs1b_checks'
ActiveJob::Base.queue_adapter = :test
ActiveRecord::Base.transaction do
  name = "latency_#{SecureRandom.hex(5)}"
  password = SecureRandom.hex(24)
  actor = User.create!(username:name,email:"#{name}@example.test",password:password,invitation_code:User::INVITATION_CODES.first)
  LeadIntelligence::Business.for_key('devforge').memberships.create!(user:actor,role:'owner')
  times = Hash.new { |h,k| h[k]=[] }
  5.times do
    session = ActionDispatch::Integration::Session.new(Rails.application)
    session.host! 'localhost:3000'
    session.get('/users/sign_in')
    token = Nokogiri::HTML(session.response.body).at_css('meta[name="csrf-token"]')&.[]('content')
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    session.post('/users/sign_in',params:{authenticity_token:token,user:{login:name,password:password}})
    raise 'Sign-in failed' unless session.response.redirect?
    times['sign_in_ms'] << ((Process.clock_gettime(Process::CLOCK_MONOTONIC)-start)*1000).round(2)
    %w[/ /lead_intelligence /agents].each do |path|
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      session.get(path)
      raise 'Page failed' unless session.response.status == 200
      times[path] << ((Process.clock_gettime(Process::CLOCK_MONOTONIC)-start)*1000).round(2)
    end
  end
  puts JSON.generate(times)
  raise ActiveRecord::Rollback
end
