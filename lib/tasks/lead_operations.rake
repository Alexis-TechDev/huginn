namespace :lead_intelligence do
  desc 'Prepare a paused comments source for an owned Facebook PAGE_AGENT_ID. VERIFY=1 checks read access before enabling.'
  task prepare_facebook_comments: :environment do
    page = Agents::CustomerSourceAgent.find(ENV.fetch('PAGE_AGENT_ID'))
    abort 'Expected an authorized DevForge Page configuration' unless page.options['platform'] == 'facebook_page' &&
      page.options['business'] == 'devforge' && page.user.lead_intelligence_businesses.where(active:true,key:'devforge').exists?
    source = page.user.with_lock do
      page.user.agents.where(type:page.type,name:"#{page.name} comments").first_or_create! do |agent|
        agent.options = page.options.slice('business','page_id','asset_credential','queries','locations').merge('platform'=>'facebook_comments')
        agent.disabled = true
      end
    end
    if ENV['VERIFY'] == '1'
      abort 'Page configuration differs from the comments source' unless source.options['page_id'] == page.options['page_id'] &&
        source.credential_name == page.credential_name
      begin
        source.verify_facebook_comments!
        source.update!(disabled:false)
      rescue IOError, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, JSON::ParserError => e
        reason = e.instance_of?(IOError) ? e.message : "Facebook verification failed (#{e.class})"
        source.memory['error'] = reason
        source.memory['authorization_checked_at'] = Time.current.iso8601
        source.disabled = true
        source.save!
        abort reason
      end
    end
    puts "Comments source ##{source.id} #{source.disabled? ? 'disabled' : 'enabled'}"
  end

  desc 'Install daily customer discovery and paused owned-Page sources for USER_ID'
  task install_customer_sources: :environment do
    user = User.find(ENV.fetch('USER_ID'))
    nigeria = ['Nigeria','Nigerian','Lagos','Abuja','Port Harcourt','Rivers State']
    rivers = ['Port Harcourt','Rivers State','Eliozu','Woji','Choba','Rumuokoro','Eleme']
    groups = [
      ['Nigeria private project notices','myjobmag','devforge',[],[]],
      ['Nigeria website buyers','hn_search','devforge',['website Nigeria','web developer Lagos','website developer Abuja','website Port Harcourt'],nigeria],
      ['Nigeria software and app buyers','hn_search','devforge',['app developer Nigeria','custom software Nigeria','mobile application Lagos','ecommerce Nigeria'],nigeria],
      ['Port Harcourt land buyers','hn_search','properties',['land Port Harcourt','plot Eliozu','property Woji','plot Choba'],rivers],
      ['Rivers State property buyers','hn_search','properties',['buy land Rivers State','property investment Port Harcourt','plot Rumuokoro','land Eleme'],rivers],
      ['Worldwide freelance development buyers','hn_search','devforge',['seeking freelancer website','seeking freelancer application','hire web developer'],[]],
      ['DFS DevForge owned Facebook Page','facebook_page','devforge',[],[]],
      ['Alexis Prime Properties owned Facebook Page','facebook_page','properties',[],[]]
    ]
    user.with_lock do
      groups.each do |name,platform,business,queries,locations|
        next unless user.lead_intelligence_businesses.where(active:true,key:business).exists?
        agent = user.agents.where(type:'Agents::CustomerSourceAgent',name:name).first_or_initialize
        if agent.new_record?
          agent.options = {'platform'=>platform,'business'=>business,'queries'=>queries,'locations'=>locations}
          agent.disabled = platform == 'facebook_page'
          agent.save!
        end
        puts "#{name} ##{agent.id} disabled=#{agent.disabled?}"
      end
    end
  end

  desc 'Prepare a disconnected, disabled social receiver for USER_ID, PLATFORM and BUSINESS'
  task prepare_social_discovery: :environment do
    hosts = {'facebook'=>['facebook.com'], 'instagram'=>['instagram.com'], 'linkedin'=>['linkedin.com'],
             'x'=>['x.com','twitter.com'], 'reddit'=>['reddit.com'], 'tiktok'=>['tiktok.com']}
    platform = ENV.fetch('PLATFORM')
    business = ENV.fetch('BUSINESS')
    allowed_hosts = hosts.fetch(platform)
    user = User.find(ENV.fetch('USER_ID'))
    raise 'Business membership required' unless user.lead_intelligence_businesses.where(active:true,key:business).exists?
    user.with_lock do
      name = "#{platform} authorized discovery (#{business})"
      receiver = user.agents.find_or_initialize_by(type:'Agents::LeadDiscoveryAgent',name:name)
      if receiver.new_record?
        receiver.disabled = true
        receiver.options = {'business'=>business,'provider_agent_ids'=>Agents::LeadDiscoveryAgent.providers_for(user,business).map(&:id),
                            'intent_filters'=>{'allowed_hosts'=>allowed_hosts}}
        receiver.save!
      end
      puts "Receiver ##{receiver.id} disabled=#{receiver.disabled?} sources=#{receiver.sources.count}"
    end
  end

  desc 'Attach the Nigeria-first public procurement collector to an approved DevForge receiver'
  task install_nigeria_development: :environment do
    user = User.find(ENV.fetch('USER_ID'))
    user.with_lock do
      collector = user.agents.find_or_initialize_by(type:'Agents::NigeriaDevelopmentNoticeAgent', name:'World Bank Nigeria development notices')
      collector.options = collector.default_options if collector.new_record?
      collector.save!
      receiver = user.agents.find_or_initialize_by(type:'Agents::LeadDiscoveryAgent',name:'DFS DevForge Nigeria development requests')
      if receiver.new_record?
        receiver.options = {'business'=>'devforge','provider_agent_ids'=>Agents::LeadDiscoveryAgent.providers_for(user,'devforge').map(&:id),
          'intent_filters'=>{'allowed_hosts'=>['projects.worldbank.org'],'locations'=>['Nigeria','Lagos','Abuja','Port Harcourt','Rivers State']}}
        receiver.save!
      end
      receiver.sources << collector unless receiver.sources.exists?(collector.id)
      puts "Nigeria development collector ##{collector.id}; receiver ##{receiver.id}"
    end
  end

  desc 'Install scheduled reviewer reminders and World Bank property monitoring for USER_ID'
  task install_operations: :environment do
    user = User.find(ENV.fetch('USER_ID'))
    user.with_lock do
      [Agents::LeadFollowUpAgent, Agents::WorldBankPropertyAgent].each do |type|
        agent = user.agents.find_by(type: type.sti_name)
        unless agent
          agent = type.new(user:user, name: type == Agents::LeadFollowUpAgent ? 'CRM reviewer follow-ups' : 'World Bank property procurement')
          agent.options = agent.default_options
          agent.save!
        end
        if type == Agents::WorldBankPropertyAgent
          receiver = user.agents.where(type: 'Agents::LeadDiscoveryAgent').detect { |a| a.options['business'] == 'properties' }
          raise 'Configure a properties discovery receiver first' unless receiver
          receiver.sources << agent unless receiver.sources.exists?(agent.id)
        end
        puts "#{type.name} ##{agent.id} schedule=#{agent.schedule} disabled=#{agent.disabled?}"
      end
    end
  end

  desc 'Read-only integration, source and queue diagnostics for USER_ID'
  task readiness: :environment do
    user = User.find(ENV.fetch('USER_ID'))
    puts "Reviewer account active=#{user.active_for_authentication?}"
    user.agents.where(type:'Agents::OpenaiLlmAgent').each do |agent|
      puts "AI ##{agent.id} model=#{agent.options['model']} timeout=#{agent.options['request_timeout']}s retries=#{agent.options['lead_retry_limit']}"
    end
    puts "OpenAI deployment or named owner key present=#{ENV['OPENAI_API_KEY'].present? || user.user_credentials.exists?(credential_name:'openai_api_key')}"
    user.lead_intelligence_businesses.where(active: true).each do |business|
      configured = LeadIntelligence::CompanyTelegram.snapshot(business, 'test').present?
      puts "Company Telegram #{business.key} verified destination configured=#{configured}"
    end
    puts "SMTP reviewer destination=#{ENV['LEAD_ALERT_EMAIL'].present?} login=#{ENV['SMTP_USER_NAME'].present?} password=#{ENV['SMTP_PASSWORD'].present?} TLS=#{ENV['SMTP_SSL']=='true' || ENV['SMTP_ENABLE_STARTTLS_AUTO']=='true'}"
    puts "Queue failed=#{Delayed::Job.where.not(failed_at:nil).count} oldest_ready=#{Delayed::Job.where(failed_at:nil,locked_at:nil).where(run_at: ..Time.current).minimum(:run_at)&.iso8601 || 'none'}"
    user.agents.where(type:[Agents::LeadFollowUpAgent.sti_name, Agents::WorldBankPropertyAgent.sti_name]).each do |a|
      puts "#{a.name} last_check=#{a.last_check_at} healthy=#{a.working?} last_error=#{a.last_error_log_at}"
    end
    user.lead_intelligence_sources.each do |source|
      puts "Feed ##{source.id} latest=#{source.scan_history.last&.slice('at','error') || 'no recorded scan'}"
    end
    puts "Reminder audits #{LeadIntelligence::Reminder.joins(:lead).where(lead_intelligence_leads:{user_id:user.id}).group(:state).count}"
  end
end
