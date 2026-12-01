# DFS Lead Intelligence System operations

Use the existing Compose project from the Huginn root. In PowerShell on Docker Desktop set the CLI path if needed.

```powershell
$env:Path = "$env:LOCALAPPDATA/Programs/DockerDesktop/resources/bin;$env:Path"
$compose = @('compose','--env-file','.env.lead-local','-f','docker/single-process/lead-intelligence.local.yml')
docker @compose exec -T worker bundle exec rake lead_intelligence:readiness USER_ID=1
```

Open the DFS Lead Intelligence workspace at `http://localhost:3000/lead_intelligence`. The Workflows and Live Discovery pages link to the underlying Huginn agents and logs. Settings links to account, credentials and administration.

## Reviewers and reminders

The lead owner is its assigned reviewer. The reviewer’s verified internal account address must be correct before enabling SMTP. Set LEAD_ALERT_EMAIL to the internal alert destination and EMAIL_FROM_ADDRESS to the verified sender. Initial lead alerts go to LEAD_ALERT_EMAIL. Due reminders go to the lead owner's account email. Configure SMTP_SERVER, SMTP_PORT, SMTP_USER_NAME, SMTP_PASSWORD and the relay's SSL or STARTTLS setting. For Telegram set LEAD_TELEGRAM_BOT_TOKEN and LEAD_TELEGRAM_CHAT_ID for lead alerts. Set the owner's Huginn credential reviewer_telegram_chat_id to their internal chat ID for follow-ups. Verify the chat belongs to that reviewer. Never use public post contact details as destinations.

For each CRM owner run `bundle exec rake lead_intelligence:install_operations USER_ID=<id>` with a properties discovery receiver already installed. Five-minute reminders respect business channel mutes and terminal stages. Rescheduling to a different due time permits a new reminder. An open-connection failure retries once after at least five minutes. A read timeout or crash after the database claim needs manual reconciliation with relay logs. See Live discovery for the sweep heartbeat and per-channel audit.

## Local Ollama for this installation

The Windows host runs `qwen2.5:1.5b`. From the worker, check `curl -fsS http://host.docker.internal:11434/api/tags` before running the AI Intelligence connection test. The CRM profile uses `http://host.docker.internal:11434/v1`. The profile installer command is `bundle exec rake lead_intelligence:configure_ai USER_ID=1 PROVIDERS=ollama`. It selects only Ollama, leaves the paid OpenAI profile unscheduled and disabled, and keeps both profiles available for explicit configuration.

The CRM allows one Ollama request across Rails processes, with a 120-second profile timeout capped by Huginn’s outbound network limit, zero retries, temperature zero and a 320-token output limit. A busy, unavailable or invalid provider returns deterministic local analysis. The provider selects a business-specific response template and reports request clarity. Rules fix the classification, score, priority and verified facts. A missing location or budget stays unset. [Ollama OpenAI compatibility](https://docs.ollama.com/api/openai-compatibility)

## Business-specific alert routing

Set LEAD_ALERT_EMAIL_DEVFORGE and LEAD_ALERT_EMAIL_PROPERTIES for the two internal alert mailboxes. Set LEAD_TELEGRAM_CHAT_ID_DEVFORGE and LEAD_TELEGRAM_CHAT_ID_PROPERTIES for the two internal chats. The older LEAD_ALERT_EMAIL and LEAD_TELEGRAM_CHAT_ID are shared fallbacks. Leave those fallbacks unset to avoid sending a business's alerts to the other business's destination. Mute a channel in that business's Notifications settings to suppress delivery.

The installation shares LEAD_TELEGRAM_BOT_TOKEN and the SMTP transport configuration (SMTP_SERVER, SMTP_PORT, SMTP_USER_NAME, SMTP_PASSWORD, SMTP_AUTHENTICATION, SMTP_SSL or SMTP_ENABLE_STARTTLS_AUTO, and EMAIL_FROM_ADDRESS). Set LEAD_CRM_URL to the address reachable by reviewers. Recreate web and worker after setting these values. Alert history stores channel, claim time, outcome and sanitized error class. Restart recovery preserves claims. Confirm an uncertain delivery with the relay before attempting manual resend.

The owner receives follow-up email at their account address. For Telegram set the owner's private Huginn credential reviewer_telegram_chat_id_devforge or reviewer_telegram_chat_id_properties, with reviewer_telegram_chat_id as the shared fallback. Clear the follow-up date to cancel it, change the date to reschedule, or mark the lead converted, lost, archived or not interested to stop reminders. A different timestamp starts a new occurrence.

## Integration diagnostics

Open AI intelligence in a business dashboard. Select an owned provider profile, configure the account-scoped openai_api_key credential or OPENAI_API_KEY, choose an available model, then test the connection. Keep TLS certificate verification enabled. Ollama typically needs no key. Use a locally installed model and make the service reachable from the worker at host.docker.internal:11434. Do not expose an unauthenticated Ollama listener publicly. Save the receiver's primary and fallback order after a successful probe. Check Notifications for Telegram and SMTP test controls. Test only with an internal destination. Recreate web and worker after changing Compose environment settings.

## Property discovery

The World Bank collector scans up to 50 Nigeria notices plus 50 worldwide results for each of two property-related searches daily. Search results may overlap. Qualification requires a published buyer-side solicitation, a future deadline and an explicit property-acquisition or consultancy subject. It preserves the official notice URL and credits the World Bank source. Nigerian locations get existing preference weighting. Coverage is procurement and primarily English. Household buyers require an additional licensed or permissioned source. [Public dataset and attribution terms](https://datacatalog.worldbank.org/search/dataset/0037795/world-bank-procurement-notices)

## Queue, source and security checks

Run readiness from the worker and inspect failed jobs, the oldest ready job, the agent heartbeat and source errors. A reminder heartbeat older than 15 minutes, a property poll older than 30 hours or a growing ready queue requires investigation. Use Huginn agent logs for poll errors and delayed job logs for execution failures. HTTP 429 and temporary source failures are retried on the next scheduled poll. Keep the CRM bound to loopback for local use. Before public deployment, enable HTTPS, use authenticated access, restrict database and model listeners, and store credentials outside version control. Business isolation and CSRF are covered by the Docker dashboard suite. Transport secrets, raw provider responses and public post contents are excluded from readiness output.

## Backup and recovery

With Docker Desktop's Linux context selected, run `./script/backup-lead-db.ps1 -Directory <existing-private-directory>` in PowerShell 7.4 or later. It creates a transaction-consistent PostgreSQL custom archive and prints its SHA256. Use an encrypted directory with access limited to backup operators. Copy to protected off-host storage and verify the hash after transfer. Store application keys and deployment environment settings separately in a secret manager. Never commit the dump. Set an operator-owned retention schedule and recovery objectives.

Restore into a newly provisioned, isolated PostgreSQL 18 instance. Create an empty database and role, copy the dump to that instance, then run `pg_restore --exit-on-error --single-transaction --no-owner -U <restore-role> -d <empty-database> <archive>`. Verify migration versions, lead and account counts, foreign keys and credential decryption with the matching application secrets before cutover. Keep workers offline during recovery verification. Plan cutover separately from the restore drill.

Historical verification is summarized in docs/PHASE_1_EXISTING_SYSTEM_AUDIT.md.
