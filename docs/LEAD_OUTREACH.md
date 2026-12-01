# DFS qualification and handoff

Open a lead and choose **Conversation and handoff**. Record the channel, provider message reference and original reply. Replaying the same reference and text on the same lead and channel returns the existing entry. Each lead retains the link to its original post.

### Reviewer workflow

1. Record the prospect's message. For requirements, budget, timeline, preferred contact method and volunteered contact details, select the appropriate action, enter the CRM inbound entry number, and quote the prospect.
2. Use **Suggest next question** or edit the draft. Review it in **Suggested response**. Approval is specific to the saved text. Each business owner or administrator can manage conversations in their authorized workspace. An owner can assign a lead to another active administrator or owner of that business.
3. Verify explicit permission to call separately. The conservative verifier recognizes standalone statements such as “Yes, you may call me.” A phone number, ambiguous assent or a conditional statement requires clarification. The entry, channel and recorded time remain available for review.
4. Choose **Qualify for human contact** once requirements, a volunteered phone number and verified permission are present. The internal Telegram handoff goes to the assigned reviewer's Huginn credential named `reviewer_telegram_chat_id_devforge` or `reviewer_telegram_chat_id_properties`, with `reviewer_telegram_chat_id` as the reviewer-specific alternative. Inspect the delivery entry in the conversation. A Telegram acceptance confirms the API response only.
5. **Take over conversation** blocks queued automated replies. **Return to AI drafting** releases human control. **Stop outreach** suppresses further sends. Record a withdrawal of call permission via **Revoke call permission**. Stop and opt-out records remain in PostgreSQL.

### Invited email

Email is the first implemented prospect transport. Configure the existing private `.env.lead-local` with an authorized sender and SMTP account using `EMAIL_FROM_ADDRESS`, `SMTP_SERVER`, `SMTP_PORT`, `SMTP_USER_NAME`, `SMTP_PASSWORD` and provider-appropriate TLS settings. Prospect sending is disabled by default for each business. The individual switches are `LEAD_OUTREACH_EMAIL_ENABLED_DEVFORGE` and `LEAD_OUTREACH_EMAIL_ENABLED_PROPERTIES`. Test with a mailbox controlled by the operator before enabling production delivery.

Record a volunteered email and a separate inbound invitation such as “Please email me at sample@example.test”. Verify the invitation using its entry number. A reviewer can approve a draft, then explicitly send it. A delivery entry distinguishes transport acceptance from an uncertain failure. Review uncertain deliveries with the provider before taking another action.

Channel modes are stored per lead and channel. Draft-only blocks dispatch. Approval-required is the default. A reviewer can authorize limited continued email replies only after an invited, approved first message was accepted. The responder recognizes an affirmative “I am still interested” reply. Other language stays available for human review. Automated outbound frequency defaults to 48 hours via `LEAD_OUTREACH_INTERVAL_HOURS`. The CRM remains available throughout.

### Optional inbound email

For each business, configure a Postmark inbound address and a distinct high-entropy HTTP Basic password through `LEAD_INBOUND_ADDRESS_DEVFORGE` and `LEAD_INBOUND_EMAIL_SECRET_DEVFORGE` or the corresponding `_PROPERTIES` variables. Configure its inbound webhook at `/lead_inbound/devforge/email` or `/lead_inbound/properties/email` on your existing public HTTPS application. Use the business key as the Basic username. The localhost installation requires an explicitly provisioned HTTPS ingress for external callbacks. This change does not provision one. Messages are matched against the original recipient, a keyed per-lead reply address and the recorded sender. The operator must configure provider-level spam and sender-authentication controls. [Postmark inbound webhook](https://postmarkapp.com/developer/webhooks/inbound-webhook)

### Social channels

Channel names in the manual conversation log identify where evidence came from. They do not activate a platform messaging API.

- Messenger and Instagram require the relevant business account, Meta app review and a Page or professional-account token with messaging permissions. Conversation eligibility and messaging windows apply. [Meta messaging requirements](https://developers.facebook.com/docs/graph-api/reference/message)
- LinkedIn messages target existing connections through the Communications API. Obtain approved product access and member OAuth authorization. [LinkedIn Communications APIs](https://learn.microsoft.com/en-us/linkedin/shared/integrations/communications/overview)
- Reddit commercial discovery requires a separate agreement. [Reddit Data API terms](https://redditinc.com/policies/data-api-terms)
- TikTok Research Tools exclude commercial users. [TikTok Research API eligibility](https://developers.tiktok.com/docs/en/research-api-faq/)
- X discovery and messaging require product-specific developer access. No X direct-message transport has been enabled or tested in this installation.

### Operational limits

The existing dashboard reports business-scoped discovery and conversion metrics. Conversation events record handoff and control changes separately from the sales stage. Handoff delivery currently records missing credentials and uncertain outcomes for manual investigation. A provider acceptance is not a read receipt. Conversation evidence and contact details are stored in PostgreSQL and included in private reviewer handoff alerts. Restrict access to the database, backups and reviewer chat. A retention period and deletion procedure for voluntarily supplied contact data are still operator decisions.

### Implementation files

- Migration: `db/migrate/20261123000000_create_lead_conversation_entries.rb`.
- Models: `app/models/lead_intelligence/{lead,conversation_entry}.rb`, `app/models/agents/lead_follow_up_agent.rb`.
- Services: `app/services/lead_intelligence/{classifier,discovery,processor,provider_analysis,ollama_analysis,alerts,outreach,approved_email}.rb`.
- Jobs: `app/jobs/{handoff_notification_job,approved_email_job,qualification_reply_job}.rb`.
- Rails endpoints and mail: `app/controllers/{lead_intelligence_controller,lead_inbound_emails_controller}.rb`, `app/mailers/lead_intelligence_mailer.rb`, `config/routes.rb`, `config/initializers/filter_parameter_logging.rb`.
- CRM views: `app/views/lead_intelligence/{show.html.erb,_conversation.html.erb,_pipeline.html.erb}`.
- Runtime: `docker/single-process/lead-intelligence.local.yml`.
- Tests: `spec/{outreach,customer_intent,feed_scanner,lead_alert}_docker_check.rb`.
