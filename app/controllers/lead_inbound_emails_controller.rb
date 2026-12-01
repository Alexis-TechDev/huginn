class LeadInboundEmailsController < ActionController::API
  def create
    business = params[:business]
    return head :not_found unless LeadIntelligence::Lead::BUSINESSES.include?(business)
    secret = ENV["LEAD_INBOUND_EMAIL_SECRET_#{business.upcase}"].presence
    return head :unauthorized unless request.authorization.to_s.start_with?("Basic ")
    authorization = ActionController::HttpAuthentication::Basic.user_name_and_password(request)
    return head :unauthorized unless secret && authorization.first == business &&
      ActiveSupport::SecurityUtils.secure_compare(authorization.last.to_s, secret)
    payload = request.request_parameters
    return head :unprocessable_entity unless payload['MessageStream'] == 'inbound'
    mailbox = payload['OriginalRecipient'].to_s
    lead_id = mailbox[/\+dfs(\d+)-/i,1]
    lead = LeadIntelligence::Lead.find_by(business:business,id:lead_id)
    return head :not_found unless lead && lead.outreach_state['email'].present? &&
      payload.dig('FromFull','Email').to_s.casecmp?(lead.outreach_state['email']) &&
      LeadIntelligence::ApprovedEmail.reply_address(lead)&.casecmp?(mailbox)
    body = payload['StrippedTextReply'].presence || payload['TextBody']
    LeadIntelligence::Outreach.record!(lead,operation:'inbound',channel:'email',reference:payload['MessageID'],body:body)
    head :ok
  rescue ArgumentError, ActiveRecord::RecordInvalid
    head :unprocessable_entity
  end
end
