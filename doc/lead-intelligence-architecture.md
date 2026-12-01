# Phase 1 — Huginn lead intelligence audit

## Baseline

The primary reference is `huginn-master.zip` in Downloads. The working tree is the
extracted `huginn-master/` plus a pre-existing Rails lead-intelligence extension.
The public GitHub repository is a Huginn fork on `master`. Its README corroborates
the event graph, local setup, and web/worker deployment model. The working tree
has no Git metadata, so its exact relationship to a remote commit is unverified.
[GitHub fork](https://github.com/Alexis-TechDev/huginn)

SHA-256 comparison found all 891 ZIP files in the working tree. Of those, 889
matched byte for byte. The two pre-existing differences were CRM routes in
`config/routes.rb` and CRM associations in `app/models/user.rb`. The extension
also contributes workspace files outside the original ZIP.

| Area | Local evidence and implementation implication |
| --- | --- |
| Runtime | `mise.toml` pins Ruby 4.0.10. `Gemfile` specifies Rails 8.1 and Devise 5. `package.json` is for existing Huginn frontend assets. Add a separately built React/TypeScript entry point served from the Rails origin. |
| Persistence | `config/database.yml` defaults to MySQL and supports PostgreSQL through `DATABASE_ADAPTER`. Use the same Huginn database and users. Choose PostgreSQL for new deployments. An existing MySQL instance can stay on MySQL until a database move is explicitly planned. |
| Identity | `ApplicationController` authenticates with Devise. Huginn scopes agents and events to users. CRM business membership is a separate authorization boundary using the same user IDs. |
| Automation | `Agent` queues `AgentReceiveJob` for linked event consumers. `HuginnScheduler` handles scheduled work. Reuse Active Job with the existing Delayed Job backend. |
| Deployment | `Procfile` uses Puma and `bin/threaded.rb`. `docker/single-process/postgresql.yml` provides an existing deployment reference. Build the customized image from the working source and run migrations before starting the web and worker release. |
| Existing CRM | `config/routes.rb`, `LeadIntelligenceController`, and `LEAD_INTELLIGENCE_SETUP.md` expose a signed-in Rails UI, feed scan, ingestion, status and follow-up updates, analysis, alerts, and CSV export. Migration `20261121000000` provides user-owned leads and sources with business slugs and an owner/fingerprint unique index. |

The extension currently scopes data by owner, so multiple users cannot share one
business workspace through memberships. Synchronous analysis and alerting can
leave persisted leads with incomplete processing, and a single `notified_at`
cannot represent partial delivery. Direct RSS fetching re-resolves the checked
hostname at connection time and limits the body after download. The current
session-plus-token ingest does not provide source-scoped verification or replay
protection. CSV export needs formula-safe handling for public text. Review these
paths before enabling external ingestion or moving existing records into shared workspaces.

## Agent inventory

| Existing agent | Use in the proposed workflow |
| --- | --- |
| `RssAgent` | Poll approved RSS/Atom URLs and emit entries. Retire the extension's standalone scanner after parity. |
| `WebsiteAgent` | Extract approved HTML and structured public responses from sites, blogs, forums and suitable HTTP APIs. |
| `WebhookAgent` | Receive trusted internal pushes. Put provider signature verification and replay protection ahead of public ingress. |
| `EventFormattingAgent`, `JsonParseAgent`, `JqAgent` | Map connector responses to common event fields. |
| `DeDuplicationAgent` | Reduce repeated upstream events. CRM uniqueness still needs a durable constraint. |
| `TriggerAgent`, `SchedulerAgent`, `DigestAgent` | Route events, trigger periodic work and batch events where durable CRM delivery tracking is unnecessary. |
| `OpenaiLlmAgent` | Existing OpenAI-compatible inference for scenarios. Inspect and reuse its shared request behavior for typed CRM analysis with provider failover. |
| `TelegramAgent`, `EmailAgent`, `EmailDigestAgent` | Reuse channel behavior for internal alerts. CRM delivery needs durable per-channel outcomes, so verify reusable transport boundaries before wiring retries. |
| `PostAgent` | Forward events to approved internal endpoints if an HTTP hop is needed. Prefer a Rails-native sink for this deployment. |
| `TwitterSearchAgent`, `TwitterStreamAgent` | Existing candidates. Verify endpoint and authentication compatibility against the provisioned X API before reuse. |

## Components to build

- A CRM intake agent that resolves its connector and workspace from trusted configuration. Normalize events into durable conversations with original text, source URL, publication date, and explicitly supplied public author details.
- Business memberships and permissions for API lists, item access, searches, exports, analytics, connector management, approval and assignment. Scheduled jobs must scope records by the same business boundary.
- A provider manager that tries configured OpenAI/Ollama endpoints in order, validates structured outputs, records usage and errors, and retries persisted conversations after both fail. Treat public text as data and grant inference no tools or side effects. Retain evidence for extracted budgets and other factual fields.
- Business-specific classification, scoring, drafts and follow-up recommendations. Apply temperature thresholds of 80, 50 and 20. Store irrelevant conversations for review and keep them out of notifications. Keep pipeline state independent of temperature.
- Search/social pagination, cursors, retries, permission-aware health checks and per-connector run logs. Use country, region, language and keyword configuration with worldwide coverage by default. Prioritize Nigerian locations for property campaigns.
- A transactional notification outbox and business-specific recipient rules. Hot and warm use both channels immediately, cold uses a daily digest, and irrelevant generates no alert. Track each channel delivery separately. If a provider accepts a send before a worker loses the response, record the outcome as uncertain where possible instead of pretending exactly-once delivery.
- CRM API and React UI for the requested workspaces, pipeline, follow-ups, lead details, live monitoring, AI intelligence, sources, automation, notification history, analytics and settings. Draft approval records the approved revision. Operators contact a lead manually from the original conversation.

## Proposed directory structure

```text
huginn-master/
  app/
    controllers/lead_intelligence/api/v1/   # Session-authenticated CRM API
    controllers/lead_intelligence/          # Signed integration endpoints
    models/lead_intelligence/              # Business-scoped records
    models/agents/lead_intelligence_ingest_agent.rb
    policies/lead_intelligence/            # Membership and role checks
    services/lead_intelligence/            # Intake, analysis, transport, reporting
    jobs/lead_intelligence/                # Process, retry, deliver, digest
  frontend/lead_intelligence/              # React/TypeScript sources
  db/migrate/                              # Additive schema, backfill and constraints
  data/lead_intelligence/                  # Credential-free Huginn scenarios
  spec/                                    # Existing RSpec layout and new feature specs
  docker/                                  # Extend the existing build strategy
  doc/lead-intelligence-architecture.md
```

## Proposed relational schema

Use `lead_intelligence_` table names, existing `users`, primary IDs, timestamps,
required foreign keys and explicit checks for bounded values. Every workspace
table carries a required business ID once backfill is complete. Use composite
foreign keys with business ID on workspace-to-workspace references to reject
cross-business associations at the database layer.

| Entity | Fields and constraints |
| --- | --- |
| Businesses | Unique slug, display name, service catalog, timezone, default locale, hot/warm thresholds. Seed `devforge` and `properties` idempotently. |
| Business memberships | Business, user, role (administrator, operator, viewer). Unique business/user. |
| Campaigns and keywords | Business, name, enabled, countries, regions, languages, schedule. Keywords belong to campaigns with a unique normalized phrase per campaign. |
| Source connectors | Business, optional campaign, kind, enabled, optional Huginn agent reference, safe configuration, credential references, cursor, health and last run. Index by business, enabled and kind. |
| Discovered conversations | Business, canonical fingerprint, original URL/text, source platform, optional public author, publication time and processing state. Unique business/fingerprint. Index processing state and next attempt. |
| Source observations | Business, connector, conversation, provider item ID, original observed URL and observation time. Unique connector/provider item ID where available. Use provider IDs and canonical URL aliases for deterministic deduplication. |
| Leads | Business, conversation, optional owner membership, pipeline status, current score and temperature, service, location, explicit budget text, intent, urgency and conversion timestamp. Unique business/conversation. Index business/status, business/temperature and owner. |
| AI analyses and lead scores | Business, conversation, provider, model, prompt version, status, attempt metadata, usage, sanitized error, extracted fields and evidence. Score history links to lead and analysis with a database check for 0–100. |
| Response drafts | Business, lead, analysis, revision, draft text, approval state, approver and approval time. Unique lead/revision. |
| Follow-ups and interactions | Business, lead, actor/assignee, due date and completion state for follow-ups. Interaction kind, note and occurrence time for activity and conversion history. Index pending dates and lead/timestamp. |
| Notification rules and deliveries | Business/channel rules and recipient references. Each delivery has a stable unique idempotency key, kind, state, attempts, retry time and provider receipt. Digest keys include business, local date, channel and destination. |
| Automation and audit logs | Business, connector/lead reference where applicable, actor, event, outcome, correlation ID, timestamp and sanitized metadata. Index business/time. |
| Credential references and provider settings | Business, credential purpose, secret-store reference, provider order, model and approved endpoint reference. Unique business/purpose. Resolve secret values in Rails or workers from environment or secret manager. |

Preserve legacy owner IDs and records during migration. Backfill business IDs
from the known slug mapping and reconcile duplicates before adding workspace
uniqueness. Assign memberships explicitly and verify the existing owner's access
and all intended sharing before exposing records through the new CRM. Preserve
legacy alert history without inferring a per-channel success from `notified_at`.

## Integrations and credentials

| Integration | Required inputs and access |
| --- | --- |
| RSS, websites, blogs and forums | Approved feed URLs or public endpoints, extraction rules and permission for collection and retention. Use publisher APIs where required. No credential for genuinely public feeds. |
| Web search | Select a search provider and plan with machine processing and retention rights. Brave is a candidate with a service key and documented query, country and language parameters. Verify the product and terms before enabling recurring ingestion. [Brave Search docs](https://api-dashboard.search.brave.com/app/documentation/web-search/get-started) |
| Reddit | Approved Data API usage, OAuth client registration and credentials as applicable, OAuth token and identifying user agent. Confirm commercial eligibility and deletion/retention obligations before rollout. [Reddit Data API guidance](https://support.reddithelp.com/hc/en-us/articles/16160319875092-Reddit-Data-API-Wiki) |
| X | Developer app and bearer token with search access, quota and billing appropriate to the chosen recent or archive endpoint. [X search docs](https://docs.x.com/x-api/posts/search/introduction) |
| Facebook | Meta app, approved Page access, relevant Page ID, Page access token and read permissions. Limit discovery to surfaces the integration can read. [Meta Page Feed](https://developers.facebook.com/docs/graph-api/reference/page/feed/) |
| Instagram | Meta app, connected professional account, account ID, access token and applicable read scopes for the chosen login flow. Coverage depends on account authorization and supported surfaces. [Instagram Platform](https://developers.facebook.com/documentation/instagram-platform/) |
| LinkedIn | Approved LinkedIn app and product access, authorized organization and OAuth token with relevant read permissions. Use permitted organization sources or approved imports. [LinkedIn Posts API](https://learn.microsoft.com/en-us/linkedin/marketing/community-management/shares/posts-api) |
| Webhooks | Per-source verification/signing secret or provider verification materials, connector identifier, timestamp and unique delivery ID. Verify signatures over the raw body and persist a replay key. |
| OpenAI | Project API key, allowed model and endpoint. Keep the key on the server and restricted to its expected origin. See the local `OpenaiLlmAgent` and `.env.example`. |
| Ollama | Private server URL and installed model. Use TLS and authentication if crossing a trusted network boundary. Configure an explicit outbound exception limited to this service. [Ollama compatibility docs](https://docs.ollama.com/api/openai-compatibility) |
| Telegram | Bot token, authorized chat ID for each business and membership allowing the bot to send there. Use `getMe` for token checks and an explicitly triggered test alert to verify chat delivery. [Telegram Bot API](https://core.telegram.org/bots/api) |
| Email | SMTP host, port, TLS settings, authentication credentials when required, verified sender and business-specific destinations. Reuse Huginn's documented SMTP settings. |
| Deployment | Existing `APP_SECRET_TOKEN`, database credentials, HTTPS hostname and encrypted backup location. Keep secrets outside the repository, UI, payloads and logs. |

Account-specific permissions, quotas and live credentials have not been tested.
Enable integrations individually after a real connection and permission check.

## Implementation sequence and release gates

1. Audit the ZIP and local extension, document the integration boundary, and establish a baseline on Ruby 4.0.10 and a disposable database. Run upstream smoke specs and exercise current migrations before changing runtime files.
2. Add business and membership models and configuration. Reuse Devise with same-origin session authentication and CSRF protection for the dashboard. Add signed integration ingress, quotas, payload limits and audit records. Verify isolation across both businesses.
3. Introduce the Huginn intake agent, durable conversation storage, deduplication and lead projection. Exercise replay, concurrent ingestion, pre-existing records and failure between persistence and queue scheduling.
4. Add provider selection, health checks, structured classification and retry. Test both provider orders, malformed output, dual failure, lead temperature boundaries and approval.
5. Wire RSS, website, webhooks and entitled search/social connectors. Reuse Huginn's outbound policy and enforce destination restrictions at connection and redirect time. Build per-channel delivery and digest handling. Exercise partial delivery, duplicate events and authorized test destinations.
6. Add versioned CRM endpoints and the responsive React dashboard. Verify all metrics against persistent records and exercise authorization across searches, CSV exports, details and mutations.
7. Run the full test matrix, including browser responsive checks, worker restarts, SMTP/Telegram integration and restore tests. Record which checks used live services.
8. Build and release the source image. Deploy Puma and the existing scheduler/worker behind HTTPS, apply migrations once per release, configure backup and restore procedures, and observe failed jobs, connector runs and delivery lag.

Phase 1 is documentation and baseline verification. The development host exposes
Node.js but no Ruby, Bundler, Docker or PostgreSQL executables on PATH. Static
source inspection is available here. Rails boot, migrations and runtime specs
require a provisioned runtime and database.
