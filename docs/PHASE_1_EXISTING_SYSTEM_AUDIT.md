# Phase 1 · Existing system audit

30 November 2026 · For DFS DevForge owner and architecture review

## Decision requested

Use the V2 branch as the integration base and port the original Rails application in reviewed slices. Keep the existing PostgreSQL instance, Huginn automation and human approval workflow authoritative until a restore rehearsal and parity tests pass. Approve the baseline and the proposed isolated sandbox before Phase 2. The repository currently lacks the DFS runtime required to replace the local installation.

## Evidence and scope

The requested fast-forward advanced Alexis-TechDev/huginn, branch dfs-intelligence-v2, from c1850b84 to ac1bd346. Read AGENTS.md, CLAUDE.md, all 13 original V2 docs and all four designs. Compared the filesystem of huginn-master with the pulled checkout before writing this report. Compared each blob at the checkpoint HEAD with the installed source and the pulled checkout. The original is an unpacked tree without Git history. File differences establish what must be reconciled, not who authored a change.

| Baseline | Finding |
|---|---|
| Original vs V2 | 978 vs 908 inspected paths. 878 shared paths have equal normalized content, 11 shared paths differ, 89 are original-only and 19 V2-only. The 19 are the two instructions, 13 specs and four design assets. |
| UI checkpoint | Bare master at 17233d2, preceded by 566ecfc. HEAD contains 34 paths in app, public and spec. 19 match the original installation, 15 differ. The checkpoint is UI recovery evidence only. The adjacent dfs-ui-review folder includes desktop, tablet and mobile captures and restored-classic material. |
| Dependencies | Matching Gemfile, Gemfile.lock, package.json and package-lock.json across the two application trees. Ruby 4.0.10, Rails 8.1.4.1, Bundler 4.1.0. Keep existing asset pipeline and delayed-job scheduler during parity work. |
| Storage and runtime | Docker Desktop desktop-linux inventory found web, worker and postgres under huginn-lead-local, all Exited (255). Exit reason was not established. The named volume huginn-lead-local_postgres-data exists. Local Compose specifies PostgreSQL 18, database and role huginn, volume at /var/lib/postgresql, loopback port 3000, and a separate bin/threaded.rb worker. |
| Recovery | Original includes script/backup-lead-db.ps1 and a documented custom-format dump, checksum and isolated restore procedure. No .dump, .backup or .sqlite3 file was found in the original tree. Off-host backups, key recovery, current row counts, applied migration versions, credential decryptability and recovery time are unverified. |
| Checks today | Compared source content and Git blobs. An ephemeral container from huginn-lead-local with network disabled, read-only root and both source trees mounted read-only successfully compiled 541 original and 489 V2 Ruby/Rake files under app, config, db, lib and spec using RubyVM::InstructionSequence.compile_file. The container had no CRM data volume. This checks syntax only. |

Source comparison normalized CRLF for files without NUL bytes. It excluded .git, log, tmp, node_modules, .bundle, vendor/bundle and vendor/cache, private .env variants, key files and common database/dump formats. It measures contents, not executable permissions, ownership or symlink semantics. Private settings and historical backups belong in an operator-controlled recovery inventory. No environment values, lead content, tokens or database dumps belong in this report.

## Preservation map

| Area | Existing assets and behavior to carry forward | Migration acceptance evidence |
|---|---|---|
| Huginn and identity | Devise users and admin access, services, credentials, agents, scenarios, links, schedules, events, agent memory, job queue and uniqueness locks. DFS changes user associations, login, root route, navbar and seed behavior. | Sign in with a restored non-production account. Check root and CRM routes, upstream Agents/Scenarios/Events, role checks, confirmation modals and one queued scan. Keep agent IDs and associations. Never run fresh seeds over restored data. |
| Business data | Seven original migrations establish or extend leads, businesses, memberships, sources, reminders, alert deliveries and conversation entries. Business keys devforge/properties, roles owner/admin/member, lead owner, source URL, fingerprint, AI evidence, pipeline state, approval, follow-ups, delivery receipts and conversation history carry semantics. Some state lives in JSON and agent memory. | Preserve migration versions, IDs, relationships, unique keys, original timestamps, approved text, stop flags and evidence for permission to call. Compare per-business counts and orphan checks. Deny cross-business read/write/export and background execution in test. |
| Collection | Huginn Website and RSS changes, lead receiver, feed scanner, Hacker News freelance and customer sources, MyJobMag, Nigerian development notices, World Bank property procurement and read-only owned Facebook Page/posts/comments. Preserve page identity guard, source URLs, authorization markers, age/location filters, object-ID and URL deduplication, retries and zero-result health. | Replay fixtures, malformed/network failures, authorization refusal, seller/job-seeker rejection. Test global vs individual job routing and hourly eligibility with external transport disabled. Distinguish property notices from verified individual buyers. |
| AI and qualification | Rule classifier, deterministic scoring, intent direction, source evidence and manual drafts. Local Ollama uses the existing OpenAI-compatible agent. Previous check found one local Ollama provider for DevForge. Preserve CPU-friendly concurrency, timeouts, fallback, structured validation and secret filtering. | Failing inference must retain rule result. Test both businesses, missing budget/location, untrusted prompts and model-output validation. Confirm no remote paid fallback before enabling any worker. |
| Internal alerts | Hot/Warm Telegram and SMTP, business/reviewer destinations, delivery claim and audit state, idempotent due reminders, reschedule/complete/cancel paths and human handoff. | Mock acceptance, failure, uncertain delivery and restart/replay. Verify a duplicate cannot deliver twice. A real SMTP delivery remains unverified in this audit. |
| Prospect communications | Existing invited-email transport defaults off by business. Inbound email endpoint requires business authentication and verifies sender and signed reply address. Text-specific draft approval, suppression, call consent evidence, qualification jobs, human takeover and stop already exist. These gates must cover every future channel. | Replay inbound reference, alter a draft after approval, revoke consent, simulate takeover racing a queued send and enforce workspace-scoped suppression. Customer-facing SMTP stays disabled in tests. |
| CRM and brand | Command Centre overview, business selector, source status, searchable lead register, Kanban, detail, conversation, operations, analytics and settings. Preserve original transparent PNGs/icons, manifest, theme controls, login and Huginn navigation. Preserve desktop/mobile behavior and the shared modal fix. | Compare against local review captures, verify 390/768/1440 widths, keyboard navigation, source link and functional stage changes. Match changed templates against checkpoint before adopting new tokens. |
| Operational assets | Original Compose, redacted logging initializer, lead setup/operations/AI Rake tasks, backup script, ten Docker regression scripts and sample feed. Existing local secret file is excluded by Git and Docker ignore rules. | Validate configuration using names/presence only. Preserve database secret and application encryption/signing material separately. Confirm DB image major version, bind address, worker settings and current provider routing before any rehearsal. |

### Historical evidence, distinct from this audit

The original LEAD_OPERATIONS.md records a WordPress Jobs source event creating a Warm DevForge lead, local Ollama analysis, a draft awaiting human approval, Telegram API acceptance after a connection retry, two deduplicated replays, and an authenticated review page. On 24 November the original worker completed queue row 3526 for comments agent 363, inspected 20 posts, retrieved zero comments and saved a healthy scan. The source, intent, ingestion, feed and notification Docker suites passed on that change. These observations belong to the original installation. They do not establish current Meta token health, a live comment/reply, current Telegram/SMTP delivery, or V2 runtime parity.

## Development integrations and permission boundary

The session's tool catalog was inspected for capabilities. Named ChatGPT plugin permission lookups returned “Use my default / Allow low-risk actions” for GitHub, Context7, Figma, Notion, Railway, Render, Apollo.io, Firecrawl, OpenSEO, Supabase, Otter.ai, Granola and Higgsfield. This is an approval setting in the development client. Provider OAuth scopes, workspace membership, billing entitlement, data residency and credentials usable by the Rails worker remain separate and unverified. Direct Git pull verified read access to the named GitHub branch. The installation search did not confirm an exact Huginn MCP grant. No permission was changed.

| Integration | Available development capability | Boundary or missing evidence |
|---|---|---|
| GitHub / Context7 | Repository, PR and check reads, plus write/merge tools; versioned library lookup | Use repo-scoped reads and pinned library versions. No push, merge, or PR in this phase. |
| Figma / bundled browser | Design inspection, export and edits; interactive UI checks | Current references are local SVGs. No Figma file or live browser parity test established. |
| Apollo.io | Company/people search, enrichment, CRM records, sequencing and sends | No contact reveal, export, outreach or credit consumption. Runtime access and consent to use a contact require separate proof. |
| Firecrawl / OpenSEO | Public extraction/monitoring; SEO and site reports | Confirm permitted URLs, robots/platform rules, scope and costs. No monitoring schedule or site crawl created. |
| Supabase / Firebase | Supabase project, SQL, migration, branch, storage-related platform administration; separate Firebase tool surface | Existing CRM is local PostgreSQL. Supabase runtime/RLS/pgvector are proposed. Keep Firebase allowlist at firebase_list_projects. No cloud database inspection or provisioning. |
| Render / Railway | Service and health inspection, deployment and resource mutation | No target workspace/environment or cost approved. No deployment, backup job, or service creation. |
| Otter.ai / Granola / Notion | Meeting retrieval, notes and approved documentation | Otter primary for authorized meetings. Granola account eligibility remains limited per owner. No meeting/customer documents read or exported. |
| Higgsfield | Creative generation and cost estimates | Optional media work only with credit approval. No generation run. |
| Codex Security / local tools | Defensive review and security scan tooling; OSV-Scanner and Gitleaks candidates | Entitlement, installed CLI versions and current findings unverified. Run authorized redacted scans against the staged import before committing it. |
| Linear / Atlassian / OpenAI Developers | Session catalog advertises issue/project tools and OpenAI setup capabilities | Named plugin-permission queries reported not installed for those names. No effective account grant inferred. Key creation, billing and metered requests require approval. |
| Mail, Telegram, Meta, Sellbird and model APIs | Original app supplies some transports directly; V2 specifies Gmail/Outlook OAuth, additional messaging, Sellbird, OpenAI and Anthropic | No new runtime scopes established. Meta access covers authorized Page surfaces only. No general Facebook search or social messaging grant. Evaluate Sellbird's exact license, API, feature boundaries, self-hosting and price in Phase 2. |

## Architecture decisions for review

1. Keep one authoritative lead, conversation and approval record. Wrap Rails with a versioned API before considering React/TypeScript or Node. Map current business keys and memberships to workspace IDs additively, dual-check denied access and reconcile before switching reads. Do not introduce a second customer database or replace Devise during parity work.
2. Retain Huginn for discovery and delayed jobs for existing execution. Give every event a workspace, source, stable ID, timestamp and provenance URL. If BullMQ or Sellbird is added later, assign a single delivery owner and use a transactional outbox and reconciliation. Avoid two schedulers polling the same source or two senders claiming the same message.
3. Keep Sellbird behind a separate service adapter. Before integration, pin a reviewed version, verify the license and boundaries between hosted and self-hosted features, and test ID mapping, draft-only operation, duplicate callbacks and suppression using synthetic tenants. No license or operational conclusion about Sellbird has been established in Phase 1.
4. Build Academy and RAG on versioned, rights-cleared documents with MIME/size validation, isolated parsing, tenant-scoped chunks and cited retrieval. Test retention, deletion, denied access and stale indexes. Gate supervisor/specialist agents on allowlisted tools, budgets, human rubric review and simulation results, including mandatory compliance. Customer text must never promote a playbook, grant permission or trigger a send.
5. Extend the existing conversation and consent state before adding a unified mailbox. Separate internal alerts, user-approved prospect mail and future autonomous modes. Require authenticated/replay-safe inbound events, delivery receipts, global stop, atomic takeover, verified pricing, opt-out and separate permission to call. Roll out manual drafting first. Autonomous conversation and social/voice transport each need an independent acceptance gate.
6. Preserve DFS identity and existing workspace navigation. The proposed navy dashboard reference has four KPI cards, discovery activity, integration status and recent leads. The Academy has upload, library and assessments; Communications has inbox, thread, composer, consent and takeover context. Treat the seven JSON colors, 8px radius and spacing scale as proposals. Use real CRM aggregates and accessible empty states. Resolve preferred classic styling vs proposed navy tokens with the owner before UI implementation.

## Sequenced implementation and recovery plan

| Gate | Work after approval | Exit criterion |
|---|---|---|
| Recovery prerequisite | Inventory current image IDs, DB size, counts, migration versions and queue/credential references under a read-only connection when the owner permits startup. Secure a checksum-verified custom-format backup and matching secrets. Restore into a separate PostgreSQL 18 instance with distinct Compose project/volume, port and credentials, workers off and egress denied. | Restore works, expected business and Huginn aggregates match, credential decryption verified without displaying a value. Owner agrees RPO/RTO and keeps original available for rollback. |
| Parity import | On a feature branch, port local-only schema/models/services first, then the 11 shared-file edits individually, controllers/jobs, UX/assets, Compose/tasks and tests. Preserve migration IDs and upstream notices. Review security and snapshots before each batch. | Disposable DB only. Run upstream Rails suite plus all ten original Docker checks. Demonstrate rule/AI fallback, zero-result success, idempotency, isolation, takeover, source provenance and responsive navigation. |
| Phase 2 | Evaluate Sellbird independently in an isolated sandbox. Compare API/MCP, license obligations, read/write permissions, resource needs, cost, tenancy and stop controls. | Reviewed go/no-go capability matrix, local stub contract and explicit exclusions. |
| Phases 3–5 | Add workspace contracts and scoped authorization, approved UI increments, provider capability registry and discovery adapters. Consider Supabase/Auth, RLS and queue changes individually. | Tenant denial and source/receipt reconciliation pass against restored baseline. Owner approves each data-boundary change. |
| Phases 6–7 | Academy, RAG, simulations, multi-agent evaluation, then unified communications and optional campaigns/appointments. | Authorized documents only, scoped retrieval and deletion tests, mock mailbox and transport contracts, approved autonomy thresholds and race-safe takeover. |
| Phases 8–9 | Security, backup/restore, accessibility, end-to-end and cost tests before a separately approved production cutover. Fence old writers, drain or reconcile queues, take final backup and compare counts before routing traffic. | One active writer/scheduler. Roll back before writes by restoring old routing. After new writes, pause workers and reconcile messages, receipts and lead changes before returning traffic. Never replay an uncertain send blindly. |

**Open owner decisions.** Identify a protected backup destination and recovery targets; approve an isolated parity environment; confirm the current UI baseline; decide the long-term tenant and identity authority; name the owner for each channel and consent policy; approve Sellbird research scope and any paid budget separately. Results remain local for review. No application implementation, external outreach, account changes or deployment were performed.


## File reconciliation appendix

Paths are relative to the application root. The list excludes the sensitive and generated locations described above.


### Original-only paths

- `LEAD_INTELLIGENCE_SETUP.md`
- `LEAD_OPERATIONS.md`
- `app/controllers/lead_inbound_emails_controller.rb`
- `app/controllers/lead_intelligence_controller.rb`
- `app/helpers/dfs_interface_helper.rb`
- `app/jobs/approved_email_job.rb`
- `app/jobs/handoff_notification_job.rb`
- `app/jobs/qualification_reply_job.rb`
- `app/mailers/lead_intelligence_mailer.rb`
- `app/models/agents/customer_source_agent.rb`
- `app/models/agents/hacker_news_freelance_agent.rb`
- `app/models/agents/lead_discovery_agent.rb`
- `app/models/agents/lead_follow_up_agent.rb`
- `app/models/agents/nigeria_development_notice_agent.rb`
- `app/models/agents/world_bank_property_agent.rb`
- `app/models/lead_intelligence/alert_delivery.rb`
- `app/models/lead_intelligence/business.rb`
- `app/models/lead_intelligence/conversation_entry.rb`
- `app/models/lead_intelligence/lead.rb`
- `app/models/lead_intelligence/membership.rb`
- `app/models/lead_intelligence/reminder.rb`
- `app/models/lead_intelligence/source.rb`
- `app/services/lead_intelligence/alerts.rb`
- `app/services/lead_intelligence/approved_email.rb`
- `app/services/lead_intelligence/classifier.rb`
- `app/services/lead_intelligence/conversation.rb`
- `app/services/lead_intelligence/discovery.rb`
- `app/services/lead_intelligence/facebook_reader.rb`
- `app/services/lead_intelligence/feed_scanner.rb`
- `app/services/lead_intelligence/intent_filters.rb`
- `app/services/lead_intelligence/ollama_analysis.rb`
- `app/services/lead_intelligence/outreach.rb`
- `app/services/lead_intelligence/processor.rb`
- `app/services/lead_intelligence/provider_analysis.rb`
- `app/views/layouts/_automation_links.html.erb`
- `app/views/layouts/_dfs_login.html.erb`
- `app/views/layouts/_dfs_metadata.html.erb`
- `app/views/layouts/_theme_switch.html.erb`
- `app/views/layouts/command_centre.html.erb`
- `app/views/lead_intelligence/_conversation.html.erb`
- `app/views/lead_intelligence/_discovery.html.erb`
- `app/views/lead_intelligence/_lead_detail.html.erb`
- `app/views/lead_intelligence/_lead_register.html.erb`
- `app/views/lead_intelligence/_metrics.html.erb`
- `app/views/lead_intelligence/_operations.html.erb`
- `app/views/lead_intelligence/_overview_activity.html.erb`
- `app/views/lead_intelligence/_overview_hero.html.erb`
- `app/views/lead_intelligence/_pipeline.html.erb`
- `app/views/lead_intelligence/_settings.html.erb`
- `app/views/lead_intelligence/index.html.erb`
- `app/views/lead_intelligence/show.html.erb`
- `db/migrate/20261121000000_create_lead_intelligence.rb`
- `db/migrate/20261121000001_create_lead_intelligence_businesses.rb`
- `db/migrate/20261121000004_add_lead_analysis_and_alerts.rb`
- `db/migrate/20261121000005_add_command_centre.rb`
- `db/migrate/20261121000006_add_follow_up_deliveries.rb`
- `db/migrate/20261121000007_create_internal_alert_deliveries.rb`
- `db/migrate/20261123000000_create_lead_conversation_entries.rb`
- `doc/lead-intelligence-architecture.md`
- `docker/single-process/lead-intelligence.local.yml`
- `docs/LEAD_DISCOVERY_SOURCES.md`
- `docs/LEAD_INTELLIGENCE_ARCHITECTURE.md`
- `docs/LEAD_OUTREACH.md`
- `lib/tasks/lead_ai.rake`
- `lib/tasks/lead_intelligence.rake`
- `lib/tasks/lead_operations.rake`
- `public/command-centre.css`
- `public/dfs-brand/devforge.png`
- `public/dfs-brand/icon-180.png`
- `public/dfs-brand/icon-192.png`
- `public/dfs-brand/icon-32.png`
- `public/dfs-brand/icon-512.png`
- `public/dfs-brand/manifest.json`
- `public/dfs-foundation.css`
- `public/dfs-theme.js`
- `public/dfs-tools.css`
- `public/dfs-workspace.js`
- `script/backup-lead-db.ps1`
- `spec/customer_intent_docker_check.rb`
- `spec/customer_source_docker_check.rb`
- `spec/data_fixtures/lead_discovery_sample.xml`
- `spec/feed_scanner_docker_check.rb`
- `spec/follow_up_docker_check.rb`
- `spec/lead_alert_docker_check.rb`
- `spec/lead_discovery_docker_check.rb`
- `spec/live_operations_docker_check.rb`
- `spec/ollama_lead_docker_check.rb`
- `spec/outreach_docker_check.rb`
- `spec/property_operations_docker_check.rb`

### Shared paths with changed contents

- `app/concerns/openai_concern.rb`
- `app/models/agents/openai_llm_agent.rb`
- `app/models/agents/rss_agent.rb`
- `app/models/agents/website_agent.rb`
- `app/models/user.rb`
- `app/views/devise/sessions/new.html.erb`
- `app/views/layouts/_navigation.html.erb`
- `app/views/layouts/application.html.erb`
- `config/initializers/filter_parameter_logging.rb`
- `config/routes.rb`
- `db/seeds/seeder.rb`

### V2-only paths at pull

- `AGENTS.md`
- `CLAUDE.md`
- `designs/communication-center.svg`
- `designs/dashboard.svg`
- `designs/design-tokens.json`
- `designs/training-academy.svg`
- `docs/AI_TRAINING_ACADEMY.md`
- `docs/COMMUNICATION_SYSTEM.md`
- `docs/DATABASE_SCHEMA.md`
- `docs/DEVELOPMENT_ROADMAP.md`
- `docs/FEATURE_REQUIREMENTS.md`
- `docs/MASTER_BLUEPRINT.md`
- `docs/PLUGIN_INTEGRATIONS.md`
- `docs/PROJECT_PROGRESS.md`
- `docs/SECURITY_POLICY.md`
- `docs/SELLBIRD_INTEGRATION.md`
- `docs/SYSTEM_ARCHITECTURE.md`
- `docs/TESTING_REQUIREMENTS.md`
- `docs/UI_UX_GUIDELINES.md`

### UI checkpoint HEAD vs both source trees

| Checkpoint path | Original | V2 |
|---|---|---|
| `app/controllers/lead_intelligence_controller.rb` | Differs | Absent |
| `app/helpers/dfs_interface_helper.rb` | Matches | Absent |
| `app/models/lead_intelligence/lead.rb` | Differs | Absent |
| `app/views/layouts/_automation_links.html.erb` | Matches | Absent |
| `app/views/layouts/_dfs_login.html.erb` | Matches | Absent |
| `app/views/layouts/_dfs_metadata.html.erb` | Matches | Absent |
| `app/views/layouts/_messages.html.erb` | Matches | Matches |
| `app/views/layouts/_navigation.html.erb` | Matches | Differs |
| `app/views/layouts/_theme_switch.html.erb` | Matches | Absent |
| `app/views/layouts/application.html.erb` | Matches | Differs |
| `app/views/layouts/command_centre.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_discovery.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_lead_detail.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_lead_register.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_metrics.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_operations.html.erb` | Matches | Absent |
| `app/views/lead_intelligence/_overview_activity.html.erb` | Matches | Absent |
| `app/views/lead_intelligence/_overview_hero.html.erb` | Matches | Absent |
| `app/views/lead_intelligence/_pipeline.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/_settings.html.erb` | Matches | Absent |
| `app/views/lead_intelligence/index.html.erb` | Differs | Absent |
| `app/views/lead_intelligence/show.html.erb` | Differs | Absent |
| `public/command-centre.css` | Differs | Absent |
| `public/dfs-brand/devforge.png` | Matches | Absent |
| `public/dfs-brand/icon-180.png` | Matches | Absent |
| `public/dfs-brand/icon-192.png` | Matches | Absent |
| `public/dfs-brand/icon-32.png` | Matches | Absent |
| `public/dfs-brand/icon-512.png` | Matches | Absent |
| `public/dfs-brand/manifest.json` | Matches | Absent |
| `public/dfs-foundation.css` | Differs | Absent |
| `public/dfs-theme.js` | Matches | Absent |
| `public/dfs-tools.css` | Differs | Absent |
| `public/dfs-workspace.js` | Differs | Absent |
| `spec/feed_scanner_docker_check.rb` | Differs | Absent |
