# Database foundation and proposed extensions

Migration `20261213000005` adds `lead_intelligence_geographic_decisions`. A composite foreign key enforces the lead and business pair. Each entry records the policy revision, source URL, origin, optional reviewer, decision and evidence as JSONB, and creation time. Lead deletion removes its geographic history and account deletion nullifies the actor reference. Discovery, review and re-analysis append records within their existing lead transactions. Existing leads are left unclassified until assessed. Earlier security migrations remain required.

## Phase 4B.2.4 additions

Additive PostgreSQL migrations introduce company Telegram integrations, authorized destinations, redacted configuration audits and centrally issued AI provider grants. The migrations leave existing company profiles, agents, credentials and configurations in place. Telegram tokens are encrypted with a company-specific purpose. PostgreSQL enforces one integration per business, unique verified bot IDs and distinct authorized chat IDs. AI grants reference the company policy and a single operator-owned provider resource. Existing AI policy and request tables retain accounting ownership.

Future extensions add versioned geographic policies, geographic sources and evidence, package subscriptions, quota reservations, invoices, webhook events and settlement records. See [geographic storage](GEOGRAPHIC_INTELLIGENCE.md) and [commercial storage](COMMERCIAL_ARCHITECTURE.md).

## Phase 3E communication controls

Migration 20261202000002 adds communication_stops (unique global control, initially stopped), communication_policies (unique business FK, channel permissions, disabled/stopped defaults, database-enforced manual-only enabled mode), communication_intents (composite lead/business FK, owner/creator/approver FKs, unique business/operation key, encrypted envelope, digest, revision and approval), communication_outbox (unique intent/revision, durable claim, one-attempt constraint, status and mock receipt), and communication_audits (actor/intent references and metadata-only actions/reasons).

Approval and pending outbox insertion share a transaction. Claiming commits before mock dispatch, and a claimed or uncertain record cannot be retried automatically. Explicit reviewed reconciliation records a terminal state without requeueing. Relevant lead changes cancel pending intents. No new CRM, membership or credential database was introduced. The migration ran only in dfs1b_checks; operational rollout and retention remain review gates. [Phase 3E report](PHASE_3E_COMMUNICATION_CONTROLS_REPORT.md).

## Phase 3D AI policy and usage tables

Migration 20261202000001 adds four tables, tested only in dfs1b_checks:

| Table | Scope and constraints |
|---|---|
| ai_business_policies | Unique business key FK; provider/model allowlists; nonnegative monthly logical-request and micro-USD budgets. |
| ai_model_profiles | Policy FK; unique policy/name; ranked provider/model/task configuration; disabled by default; bounded output tokens; existing credential/agent FKs only. |
| ai_generation_requests | Policy FK; unique policy/key; input digest; constrained reserved/succeeded/failed/denied status; conservative estimated cost reservation; encrypted result and response token counts. |
| ai_provider_audits | Policy and actor FKs; action/provider/model metadata without private content; application-read-only persisted records. |

Tenant scope derives from the policy FK and existing business-manager authorization. A policy-row lock serializes quota reservation. A stable key is never retried automatically, including after failure or crash; estimates remain reserved until the UTC month boundary excludes them. Operational reconciliation and retention are not automated. Encryption depends on existing Rails key material; backup/key custody requirements remain unchanged. See [Phase 3D report](PHASE_3D_AI_PROVIDER_REPORT.md).

The authoritative store is the existing PostgreSQL database. The rehearsal used PostgreSQL 18.7, with 82 applied migration versions and 20 public tables. Retain IDs, business keys, memberships, foreign keys, agent memory, event links, deduplication fingerprints, approval state and delivery receipts. Keep Devise and Huginn credential references. The current user credential model reads its value directly from the database, so database copies require secret-level protection.

Seven DFS migrations are listed in the [recovery report](PHASE_1B_RECOVERY_REPORT.md). The existing business tables and application authorization govern the recovered system. Workspace-wide RLS, a vector extension, a new authentication service and the following logical schema are design candidates. Each requires additive mapping and isolation tests before any data change. Keep this database in place during frontend work.

## Phase 3A integration infrastructure

Migration `20261201000000` adds five PostgreSQL tables. Existing business keys, memberships and leads remain authoritative.

| Table | Ownership and invariants |
|---|---|
| `integration_connections` | Business key FK. Unique public UUID identifies the receiving connection. A unique FK references an existing Huginn credential. Disabled at registration. The registering business manager must own the credential. |
| `integration_capabilities` | One row per connection and capability. The implemented capability is `observe_events`. Health and last check describe local processing, independent of remote provider availability. |
| `integration_mappings` | One-to-one association between a remote person and a Rails lead per connection. Composite FKs on connection/business and lead/business prevent cross-tenant links even for direct SQL inserts. |
| `integration_events` | Unique connection and delivery ID, SHA-256 digest of exact wire bytes, encrypted original payload, normalized event/person IDs, processing status, attempts, next retry, reason and completion time. Status and nonnegative attempts have database checks. |
| `integration_audits` | Audit rows reference a connection and optionally the existing actor. They record operations and external IDs without message contents or signing secrets. The application treats persisted audit rows as read-only. |

The inbox, capabilities and audit rows derive tenant identity through the connection FK. Rails serializes service transitions with a connection-row lock. AES-256-GCM evidence encryption uses a purpose-derived Rails key and binds ciphertext to its connection UUID and delivery ID. Recovery requires the same Rails signing-key material. Credential rotation, retention and historical decryption require an operational plan before live onboarding. [Phase 3A contracts and verification](PHASE_3A_INFRASTRUCTURE_REPORT.md).

## Future logical schema

Phase 3C migration `20261202000000` adds integration_mailboxes, integration_mail_threads, integration_mail_messages and integration_mail_matches. Existing connection IDs establish business ownership. Mailbox/provider-message IDs are unique, identity fields are immutable in PostgreSQL, and thread bindings are checked against the connection's existing lead mapping. Message envelopes are encrypted with 30-day evidence expiry. Conversation entries remain in the existing CRM table. See [Phase 3C evidence and retention](PHASE_3C_EMAIL_INGESTION_REPORT.md).

workspaces, users, memberships, roles, integrations (secret references), agents, agent_versions, agent_permissions, leads, lead_sources, companies, contacts, consent_events, suppression_entries, campaigns, campaign_members, conversations, messages, attachments, approvals, appointments, jobs, job_runs, audit_events, usage_events, documents, document_versions, document_chunks (embedding), playbooks, assessments, assessment_runs, simulations, feedback. All business records carry workspace_id; enforce RLS and server authorization, scoped foreign keys, unique provider event/message IDs, lead dedup keys, timestamps and retention. Append-only consent/audit events; transactional outbox for sends, unique idempotency keys and atomic takeover. Version migrations, backup/restore and test cross-tenant denial. Exact SQL and embedding dimensions pending audit/model selection.

## Multi-company administration

Client search profiles add services and search_keywords to lead_intelligence_businesses. The unique business key remains stable. The existing membership uniqueness index enforces one role per user and company.
