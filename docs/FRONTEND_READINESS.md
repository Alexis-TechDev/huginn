# Phase 4 backend readiness inventory

Verified 2026-12-03 against Phase 3F, based on `a78686f59cdf052e5d8b0ace11bc420ad911846f`. This is an inventory, not authorization to implement Phase 4.

## Existing interfaces

| Surface | Current interface and authority | Frontend implications |
|---|---|---|
| Login and home | Devise `/users/sign_in`; authenticated `/` resolves to `lead_intelligence#index` | Retain Rails sessions, CSRF, sign-out semantics and account restrictions. |
| CRM, business dashboards, analytics | `/lead_intelligence`, `/lead_intelligence/:id`; existing controller scopes and PostgreSQL leads | Reuse actual aggregates, filters, stages, notes, reviewer assignment and follow-up records. Never infer authority from a client business selector. |
| Discovery | POST collection `ingest`, `scan`; Huginn CustomerSourceAgent and existing scheduler | Distinguish queued work, completed zero-result scans and failures. Do not create another scheduling authority. |
| Lead analysis | POST member `analyze`; existing local agent and deterministic classifier | Existing provider path is separate from new AiManagement profiles. Do not imply profile edits already govern every discovery request. |
| Internal notifications | POST member `notify_lead`; Alerts and delivery records | Telegram/email remain internal notifications, not prospect-send tools. Live delivery was not retested in Phase 3F. |
| Outreach and history | POST member `outreach`; existing conversation entries and approval controls | Preserve human takeover, opt-out, suppression and exact revision approval. Show mock receipt status honestly. |
| Configuration | POST collection `integration`; existing server-side settings | Never return stored credentials to the browser. Existing settings are not a complete UI for Phase 3A–3E tables. |
| Huginn | `/agents`, `/scenarios`, `/events`, `/user_credentials`, `/services`, `/jobs`, `/worker_status` | Preserve existing owner/admin authorization. These general-purpose tools must not become AI tool endpoints. |
| IntegrationHub | Signed POST `/integration_hooks/:public_id`; business-manager service methods | Persistent inbox, mappings, capabilities, quarantine and retry metadata exist. No automatic event-to-mailbox orchestration. |
| MailboxIngestion | Business-scoped service, FixtureReader only | Message/thread identity and encrypted evidence exist. No Gmail/Graph OAuth, live reader, mailbox poller or management UI. Legacy `/lead_inbound/:business/email` is a separate authenticated ingestion contract. |
| AiManagement | Business-manager policies, profiles, request reservations and audits | Backend service only; local Ollama adapter, paid contracts mock-only. No Academy/RAG retrieval service or policy-settings controller. |
| CommunicationGateway | Business-manager proposal/approve/revise/dispatch/reconcile service | Only manual approval and explicit mock delivery execute. Global administrator controls global stop. No live transport, outbox poller or general gateway-settings API. |
| Sellbird | Two independent Unix-socket draft stores; no external network | No Rails bridge and no live mailbox/provider integration. Must not render them as connected workspaces. |

## Authorization and frontend contracts

Existing CRM controller scopes use authenticated ownership/assignment and permitted business membership; backend integration services independently require business management authority. These are not interchangeable authorization contracts. An admin flag alone must not become a cross-business service shortcut. Use server authorization on every lookup and mutation; preserve negative isolation tests.

The current interface is Rails-rendered HTML. React/TypeScript/Tailwind compatibility, asset bundling, authenticated JSON serializers, pagination and accessible error contracts require explicit Phase 4 design. Do not scrape HTML into a second CRM database or expose ActiveRecord attributes wholesale. New serializers must exclude credentials, encrypted evidence, private raw provider payloads and unrelated business data.

Preserve existing DFS branding, original preferred UI and `designs/` references. No assets or UI layouts were changed in Phase 3F. Charts may use existing lead/source/conversion counts; engagement, mailbox delivery, costs and SLA metrics require real supporting records, not placeholders.

## Readiness decision

Ready for architectural review and a bounded frontend using the existing CRM/backend. Not ready to promise a connected autonomous sales platform or production deployment. Missing bridges, authorization contracts, current operational migration approval and security gates are listed in [RELEASE_GATES.md](RELEASE_GATES.md). The synthetic composed test is evidence of service compatibility, not a deployed event-driven workflow.

## Phase 4A update

The opt-in workspace shell and first read-only overview contract are implemented. Existing Rails pages handle CRM and automation workflows. Use [frontend architecture](FRONTEND_ARCHITECTURE.md) for build and authorization details and the [Phase 4A report](PHASE_4A_FRONTEND_FOUNDATION_REPORT.md) for verification.
