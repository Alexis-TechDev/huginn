# Be sure to restart your server when you modify this file.

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += [
  :note, :edit_value, :passw, :secret, :token, :chat_id, :_key, :crypt, :salt, :certificate, :otp, :ssn, :conversation, :outreach_state, :OriginalRecipient, :MailboxHash, :From, :To, :Cc, :Bcc, :Subject, :Headers, :Attachments, :ReplyTo, :TextBody, :HtmlBody, :StrippedTextReply
]
