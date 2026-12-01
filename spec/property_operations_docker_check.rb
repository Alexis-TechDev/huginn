ActiveRecord::Base.transaction do
  user=User.find_by!(username:'admin')
  agent=Agents::WorldBankPropertyAgent.new(user:user,name:'Rollback World Bank source')
  agent.options=agent.default_options
  agent.save!
  valid={'notice_type'=>'Invitation for Bids','notice_status'=>'Published','bid_description'=>'Property valuation consultancy in Port Harcourt',
         'id'=>'OP12345','project_ctry_name'=>'Nigeria','submission_deadline_date'=>2.days.from_now.iso8601}
  rows=[valid, valid.merge('id'=>'OP2','notice_type'=>'Contract Award'),valid.merge('id'=>'OP3','submission_deadline_date'=>1.day.ago.iso8601),valid.merge('id'=>'OP4','bid_description'=>'Laptop purchase'),valid.merge('id'=>'OP5','bid_description'=>'Land Acquisition Information Management System')]
  response=Struct.new(:success?,:body,:status).new(true,{'procnotices'=>rows}.to_json,200)
  transport=Object.new
  transport.define_singleton_method(:get){|*|response}
  agent.define_singleton_method(:faraday){transport}
  2.times {agent.check}
  raise unless agent.events.count==1 && agent.working?
  c=LeadIntelligence::Conversation.new(agent.events.first.payload)
  result=LeadIntelligence::Classifier.call(c,businesses:['properties'],filters:LeadIntelligence::IntentFilters.new)
  raise unless result && result[:business]=='properties' && result[:score]==75
  ['I am looking for buyers for land in Lagos','I am selling land in Abuja','We need buyers for land in Lagos','Looking to rent a house in Abuja'].each do |text|
    raise if LeadIntelligence::Classifier.call(LeadIntelligence::Conversation.new(url:c.url,content:text),businesses:['properties'])
  end
  response[0]=false
  response.status=429
  agent.check
  raise if agent.working?
  puts 'PASS open notice, expired, awarded, unrelated, Nigeria priority, seller, replay, health after 429'
  raise ActiveRecord::Rollback
end
