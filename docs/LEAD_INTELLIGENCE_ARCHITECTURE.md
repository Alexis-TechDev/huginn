# Global AI Lead Intelligence Platform — Phase 1 Architecture Report

Date: 2026-11-21

## Executive summary

The supplied archive is a Rails 8.1 Huginn application. Huginn remains the correct host for this product: it already provides authenticated users, agent ownership, event propagation, scenarios, scheduled/background execution, and a mature collection of source and delivery agents.

The working tree already contains an additive `LeadIntelligence` extension. It does not replace the automation engine and does not create a second user system. The extension currently provides a minimal per-user CRM for RSS/Atom sources, deterministic classification with an optional OpenAI-compatible endpoint, synchronous Telegram/email alerts, follow-up fields, and CSV export.

It is not yet the full platform described in the brief. In particular, the current code does not yet provide strict multi-business memberships/roles, a connector registry for all permitted sources, provider health/failover, durable notification delivery/retry logs, interaction history, analytics APIs, or a React/TypeScript dashboard.

## Repository architecture

| Area | Existing implementation | Reuse decision |
| --- | --- | --- |
| Web application | Rails controllers/views, `ApplicationController` | Extend existing Rails app |
| Authentication | Devise-backed `User` model | Reuse; do not add a second identity store |
| Automation | `Agent`, scenarios, links, events | Keep as the orchestration backbone |
| Scheduling/workers | Scheduler agents, Delayed Job, threaded runner / worker processes | Reuse for scans and asynchronous processing |
| Persistence | Active Record migrations; MySQL default, PostgreSQL supported | Add CRM tables to the existing database |
| Collection | `RssAgent`, `WebsiteAgent`, `WebhookAgent`, plus many platform agents | Wrap/configure existing agents before adding custom connectors |
| AI | `Agents::OpenaiLlmAgent` | Reuse for Huginn event workflows; share provider abstractions with CRM processing |
| Delivery | `TelegramAgent`, `EmailAgent` and related agents | Reuse for event workflows; add an outbox for CRM alerts |
| UI | Rails views and Bootstrap/Sprockets assets | Keep existing admin UI; add the React dashboard incrementally |

## Reusable agents

The archive contains these direct matches for the requested workflow:

- Collection: `RssAgent`, `WebsiteAgent`, `WebhookAgent`, `TwitterSearchAgent`, `TwitterStreamAgent`, `RedditAgent`, and other optional platform agents where credentials and platform permissions exist.
- Processing: `DeDuplicationAgent`, `EventFormattingAgent`, `JsonParseAgent`, `JavaScriptAgent`, `OpenaiLlmAgent`, `SentimentAgent`, and `TriggerAgent`.
- Delivery: `TelegramAgent`, `EmailAgent`, `EmailDigestAgent`, `SlackAgent`, `WebhookAgent`, and other notification agents.
- Runtime: schedules, events, scenarios, delayed jobs, and agent logs.

No unrestricted access to X, Meta, LinkedIn, Reddit, or other platforms should be assumed. Each connector must use an official API, an authorized integration, or a permitted public feed.

## Current extension inventory

The additive extension currently consists of:

- `LeadIntelligence::Lead` and `LeadIntelligence::Source` Active Record models.
- One migration creating `lead_intelligence_leads` and `lead_intelligence_sources`.
- `LeadIntelligence::Processor` for URL fingerprinting, rule-based classification, optional OpenAI-compatible analysis, draft replies, and best-effort alerts.
- `LeadIntelligence::FeedScanner` for approved HTTPS RSS/Atom feeds with basic private-address checks.
- A Rails controller and views under `/lead_intelligence`.
- A scheduled `lead_intelligence:scan` rake task.

The current implementation is intentionally a Phase 1 slice. Its own setup document correctly notes that provider failover, durable delivery, richer authorization, and production hardening remain outstanding.

## Target domain model

The current two-table extension should evolve into these business-scoped entities in the existing database:

- `businesses`: stable key, name, category, branding, active flag.
- `business_memberships`: user, business, role, authorization timestamps.
- `monitoring_campaigns`: business, owner, name, geography/language filters, enabled state.
- `search_keywords`: campaign, phrase, intent, locale, enabled state.
- `source_connectors`: campaign, connector kind, endpoint/configuration, status, last error, last success.
- `discovered_conversations`: connector, business, canonical URL/fingerprint, source payload, publication metadata, processing state.
- `leads`: business, conversation, score/temperature, status, ownership, follow-up state.
- `ai_analyses`: lead/conversation, provider/model, structured result, prompt version, error state.
- `response_drafts`: lead, body, approval state, reviewer, reviewed timestamp.
- `interactions`: lead, channel, direction, body/summary, actor, occurred timestamp.
- `follow_ups`: lead, due time, status, owner, completion timestamp.
- `notifications` and `notification_deliveries`: lead/event, channel, idempotency key, status, attempts, provider response, retry time.
- `automation_logs`: business, connector/job, severity, event payload, error details.
- `api_credentials`: encrypted provider references and metadata; never expose secret values to the client.

Every business-owned table must have a business foreign key (or be reachable through one), indexes for business/status/time queries, and unique constraints for idempotency. Existing Huginn `users`, `agents`, `events`, and `delayed_jobs` remain shared infrastructure.

## Proposed directory structure

```text
app/
  controllers/lead_intelligence/
  models/lead_intelligence/
  services/lead_intelligence/
    connectors/
    providers/
    notifications/
  jobs/lead_intelligence/
  mailers/
  views/lead_intelligence/
  frontend/lead_intelligence/       # React + TypeScript entry point
config/
  initializers/lead_intelligence.rb
db/migrate/
docs/
  LEAD_INTELLIGENCE_ARCHITECTURE.md
spec/
  models/lead_intelligence/
  services/lead_intelligence/
  requests/lead_intelligence/
```

The React dashboard should be introduced as a bounded frontend entry point inside Huginn’s asset/build pipeline or as a separately built bundle served by Rails. It should consume authenticated Rails JSON endpoints and must not contain provider secrets.

## Required credentials and external dependencies

- Database connection: existing Huginn `DATABASE_*` settings; PostgreSQL is preferred for production but not mandatory for the first migration.
- OpenAI-compatible provider: base URL, model, API key, timeout and usage/error logging.
- Ollama: local/private base URL, installed model, health-check policy; restrict network destinations.
- Telegram: bot token and chat ID.
- Email: existing Huginn SMTP configuration plus alert recipient(s).
- Optional official source credentials: search API, Reddit, X, Meta, LinkedIn, and any other connector-specific credentials, each scoped and encrypted.
- Application secrets and webhook signing secrets through environment variables or a secret manager.

## Implementation sequence

1. Foundation: seed the two businesses, add business memberships and authorization policy, define provider/notification configuration without exposing secrets, and add request/model specs.
2. Ingestion: normalize existing Huginn events into `discovered_conversations`; add connector status/error records and idempotent processing.
3. Intelligence: extract provider interfaces, OpenAI/Ollama health checks and fallback, structured analysis validation, prompt-injection isolation, and retryable jobs.
4. CRM: expand leads, response drafts, interactions, follow-ups, ownership and conversion tracking.
5. Notifications: add an outbox and delivery attempts, then route hot/warm/digest policies through Telegram and email.
6. Dashboard: add authenticated JSON endpoints and build the React/TypeScript workspace UI against real records.
7. Hardening: authorization, SSRF/DNS-rebinding controls, rate limits, audit logs, backups, mobile QA, and deployment documentation.

## Phase 1 findings and immediate next steps

- Existing authentication is global Huginn user authentication; lead records are currently isolated by `user_id`, not by explicit business memberships.
- The current ingestion endpoint is authenticated and token-checked, which is appropriate for internal use but is not a signed external webhook API.
- The current feed scanner accepts only HTTPS URLs and performs basic private/loopback address checks. It still needs redirect validation, DNS-rebinding protection, and administrator-only source management before production.
- The current fingerprint uses business plus canonical URL, which prevents duplicate alerts for the same URL per user but does not yet handle content-only sources or cross-connector identity resolution.
- Notifications are synchronous and best-effort; failure can prevent the lead from being marked notified and there is no delivery log or retry schedule.
- The first implementation slice should therefore be business/membership foundations and test coverage around isolation/idempotency before adding more connectors or UI surface.
