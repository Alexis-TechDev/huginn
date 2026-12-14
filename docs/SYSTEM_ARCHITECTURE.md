# Architecture

Discovery runs commercial classification followed by deterministic [geographic assessment](GEOGRAPHIC_INTELLIGENCE.md). Feed and customer scans capture their company targeting revision before collecting candidates. The shared intake checks the revision and source authorization again in the write transaction. Company policy and lead access remain separate. Future entitlement checks can enter at the company admission and persistence boundaries without changing the evidence evaluator.

Phase 4B.3B.2 separates the bounded language interpreter from catalogue resolution, commercial classification and policy evaluation. Its claim interface carries the asserted dimension, candidate phrase, source context and stance. A future advisory interpreter would need company-scoped authorization and validated evidence drawn from the exact source. Rails owns qualification, persistence and communication authorization. The current adapter is deterministic and local. Reviewer events are stored separately from source facts and reapplied by dimension after the existing lead and policy checks.


## Commercial multi-company programme

Rails and PostgreSQL remain the system of record. Shared operator AI and geography services execute only with company authorization and usage accounting. Company Telegram, external accounts, geographic policies, private memory, Academy and Sellbird remain scoped. The subscription authority and verified-payment settlement are planned inside Rails. See the [blueprint](MASTER_BLUEPRINT.md) and [implementation sequence](DEVELOPMENT_ROADMAP.md).

Phase 3D introduces a backend-only AI management service alongside existing lead analysis. Rails business-manager permissions control policies and ranked model profiles; PostgreSQL serializes request/budget reservations and stores encrypted advisory results. Ollama reuses the existing Huginn agent and inference lock. OpenAI and Anthropic contracts accept deterministic mock transports only; enabling a profile cannot enable paid HTTP. No generated output can mutate consent, approvals, ownership or sending state through this service. Cited knowledge is an untrusted context boundary for future authorized retrieval. Existing discovery callers remain unchanged. [Phase 3D report](PHASE_3D_AI_PROVIDER_REPORT.md).
Rails, Huginn and the existing PostgreSQL database are the approved foundation. Rails owns authentication, business authorization, CRM records, consent, drafts and approval. Huginn owns scheduled discovery and its delayed-job worker. Ollama remains the local provider with deterministic fallback. The recovery rehearsal and its evidence are recorded in [Phase 1B](PHASE_1B_RECOVERY_REPORT.md).

React, TypeScript and Tailwind are the frontend direction pending compatibility and accessibility review. Preserve the Rails interface during that work. Introduce Node.js orchestration or a second queue only for a demonstrated need with a single owner for each side effect. Sellbird is a future separate service behind an adapter, gated on owner review of this recovery. Configurable OpenAI and Anthropic providers are future opt-ins with independent authorization and budget controls. Supabase migration is deferred.

Phase 3B prepares two standalone Sellbird draft workspaces, each with a private volume, Unix socket, service UID and signing identity. Both use the pinned upstream SQLite state engine. Their namespaces have no external network, database connection, native sending workers or published ports. The local relay can store an unaddressed proposal pending review. Phase 3A's Rails integration hub remains separate. Bridging proposals to it requires a later architectural decision. [Isolation configuration and verification](PHASE_3B_SELLBIRD_ISOLATION_REPORT.md).

Use provider adapters with typed contracts, health checks, retry/backoff, idempotency, capability flags and sandbox mode. Inbound webhooks -> durable event queue -> normalization -> CRM -> agent context -> policy/approval -> outbound adapter -> audit. Supervisor coordinates discovery, research, qualification, sales, follow-up, marketing, appointment, compliance and reporting agents. Future OpenAI and Anthropic adapters may share approved workspace knowledge; use authorized runtime APIs, not assumed consumer subscription access. Codex/Claude Code are development tools, not required production workers. Always-on hosting, budget limits and emergency stop.

## Phase 3F verified integration boundaries

The foundations are compatible under explicit synthetic composition, but remain deliberately separate: Sellbird relay has no Rails bridge; IntegrationHub does not automatically invoke mailbox reconciliation; MailboxIngestion has only FixtureReader; AiManagement is not automatically the existing discovery provider selector; CommunicationGateway is mock-only with no live outbox poller. Huginn remains the discovery scheduler. No second CRM or queue was introduced. The final gateway rechecks existing draft-only mode; custom source and Telegram clients now apply the shared outbound proxy helper. Review [verification report](PHASE_3F_INFRASTRUCTURE_VERIFICATION_REPORT.md) and [frontend contract inventory](FRONTEND_READINESS.md) before implementing an interface that implies these bridges exist.

## Phase 4A Rails-hosted frontend

React, TypeScript and Tailwind now provide an opt-in overview at `/workspace`. Rails serves the shell and an explicit scoped summary, reuses Devise and CRM access rules, and owns all writes. Existing assets and routes continue to serve the CRM and Huginn tools. Node is used at build and test time. See [frontend architecture](FRONTEND_ARCHITECTURE.md).

## Multi-company administration

Client company workspaces use generated business keys and explicit source scope. Active memberships gate workspace access. Existing lead ownership and assigned-reviewer rules apply across the workspace.
