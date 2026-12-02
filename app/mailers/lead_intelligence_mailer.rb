class LeadIntelligenceMailer < ActionMailer::Base
  def approved_reply(lead, draft, recipient)
    raise LeadIntelligence::CommunicationGateway::Denied, 'Prospect delivery requires the communication gateway; external delivery is disabled'
  end

  def follow_up(lead_id, reviewer_id)
    lead = LeadIntelligence::Lead.find(lead_id)
    reviewer = lead.assigned_reviewer
    raise ActiveRecord::RecordNotFound unless reviewer.id == reviewer_id
    mail(from: email_address_with_name(ENV.fetch('EMAIL_FROM_ADDRESS'), 'DFS Lead Intelligence'), to: reviewer.email, subject: 'DFS Lead Intelligence · Follow-up due',
         body: "Follow-up due #{lead.next_follow_up_at}\n#{LeadIntelligence::Alerts.message(lead)}")
  end

  def connection_test(business)
    mail(from: email_address_with_name(ENV.fetch('EMAIL_FROM_ADDRESS'), 'DFS Lead Intelligence'), to: LeadIntelligence::Alerts.destination(business, 'email'),
         subject: 'DFS Lead Intelligence · Internal delivery test', body: 'DFS Lead Intelligence System internal notification test.')
  end

  def alert(lead_id, user_id)
    lead = LeadIntelligence::Lead.find_by!(id: lead_id, user_id: user_id)
    mail(from: email_address_with_name(ENV.fetch('EMAIL_FROM_ADDRESS'), 'DFS Lead Intelligence'), to: LeadIntelligence::Alerts.destination(lead.business, 'email'), subject: "DFS Lead Intelligence · #{lead.priority.upcase} #{lead.business} lead: #{lead.score}/100", body: LeadIntelligence::Alerts.message(lead))
  end
end
