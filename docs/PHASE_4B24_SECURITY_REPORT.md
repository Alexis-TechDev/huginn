# Phase 4B.2.4 security corrections

The development baseline is the published Phase 4B.2.3 commit 60bc6a514c9a8e416960cf0d7ac88fcab7a44a43. Independent approval of this checkpoint is required before Phase 4B.3A.

| Finding | Correction |
| --- | --- |
| HIGH-01 | Optional system-admin Telegram configuration with authenticated token encryption, independently verified bot and destination, unique identity, preferences and audit. Alerts, reminders and handoffs require the same company-scoped resolver. Queued handoffs bind configuration revision and destination IDs. Messages omit customer contact and conversation content. |
| HIGH-02 | Discovery rechecks the active business, membership, account and applicable feed or linked agent before insertion and enrichment. Company and lead snapshots protect the applicable policy and draft. Rules and provider execution stay outside write transactions. |
| MEDIUM-01 | Company creation and editing revalidate administrator status under lock. Grants serialize on the company and lock actor and recipient in ID order. Concurrent duplicates preserve the first role. |
| MEDIUM-02 | Platform administrators grant operator-owned resources to an explicit company, model and provider. Profile use and connection probes use the managed budget. Paid transport remains mock-only. Company qualification uses authorized structured local inference where configured. |
| MEDIUM-03 | HTTPS feeds validate every DNS address, pin the selected address, preserve hostname TLS verification and apply the configured egress proxy. Connections, responses and parsing remain bounded. Unsupported pinned proxy configurations fail closed. |

## Migration and compatibility

Migrations 20261213000001 and 20261213000002 add Telegram integration, destination and audit tables and AI provider grants. Both migrations ran on disposable PostgreSQL for the Rails and company-administration suites. Operational migration requires the existing backup, recovery and authorization gates.

Legacy Telegram settings do not authorize the new integration. Old queued handoffs without a revision snapshot expire. Existing model profile records and receiver settings are retained. Legacy receiver settings confer no inference permission. Company AI needs an explicit grant and managed profile. Discovery uses rules when an authorized local model is unavailable by configuration. A feed behind an HTTPS proxy or resolving only to IPv6 under enforced proxy policy fails closed pending a verified pinned tunnel for that combination.

The [implementation sequence](DEVELOPMENT_ROADMAP.md) defines future checkpoints for [geographic intelligence](GEOGRAPHIC_INTELLIGENCE.md), [central AI resources](AI_RESOURCE_MANAGEMENT.md) and [subscription, payment and reconciliation](COMMERCIAL_ARCHITECTURE.md).

## Verification

- Gate A passed with real Rails and PostgreSQL. Workspace checks passed 60 assertions and pending-edit checks passed six.
- Gate B passed with 19 Chrome tests on rerun. The real Rails scenario covered both legacy and V2 editors, separate membership revocation and actual server denial. V2 used pointer-drag automation and legacy used deterministic DOM drag events.
- Disposable company access and company profile checks passed, including grant concurrency, buyer/seller matching and RSS and Atom fixtures. The legacy discovery runner preserved original classification and source URL behavior.
- Mock prospect communication passed 30 gateway assertions and three restart/reconciliation assertions.
- Re-analyze and discovery passed 16 checks, including revocation at both initial creation and enrichment. Administration verified demotion and recipient deactivation while a grant was pending. Managed AI tests verified that an unbound profile cannot execute and a connection probe reserves budget and loses provider access on grant revocation.
- Company Telegram isolation and administration were exercised through mocked transport and Rails requests. Feed transport assertions intercepted connections before any socket opened.
- Frontend type checking, lint and JavaScript syntax checks passed. A clean build reproduced the tracked JavaScript and CSS byte for byte.

## Verification limits

No live Telegram, paid AI, geographic calls, checkout, prospect delivery or persistent workspace migrations were performed. Feed proxy and TLS configuration were inspected and exercised at the transport boundary. Live proxy and Telegram behaviour require separate approval and verification. A full-history secret scan and the remaining [production release gates](RELEASE_GATES.md) remain open.

The current mock notification, company, discovery and gateway runners are the verification entry points for this checkpoint. Older standalone delivery scripts still assume retired environment credentials, direct provider selection or pre-versioned CRM forms. Those historical scripts were outside the focused run.

Phase 4B.2.4 was published as 5e98bac6cc6a61adde8ddda961eecb9ab0829089. The subsequent independent source review identified the following follow-up items.

| Finding | Focused evidence |
| --- | --- |
| Telegram destination verification | Mock Bot API responses cover signed numeric IDs, chat type, explicit private verification receipt, group posting permissions and channel posting rights. The administrator action rechecks the configuration and stops immediately before requesting a private verification message. |
| Feed egress | The isolated socket runner uses the real HTTP CONNECT and TLS stack. Its proxy accepts only the exact validated numeric authority and opens a socket to that address. The original hostname is sent as SNI and a wrong-host certificate check fails. This proves the client contract with a compliant proxy. A production proxy and its egress controls require independent operational verification. The existing transport fails closed for unsupported pinned proxy combinations and does not fall back to a direct request. |
| Authorization and transport | The authorization boundary is the commit of a unique durable claim for the lead, event occurrence and destination. The company, membership, lead, stops and configuration are checked within that transaction. After commit, the authorized attempt may proceed without row locks. Changes committed before the boundary deny an outstanding attempt. Changes after the boundary cannot retract an in-flight or accepted request. A crash or ambiguous result may lose a notification and the same claim is never retried. The transport also refuses to execute inside an open database transaction. |
| Destination uniqueness | One Telegram chat belongs to one company, even with separate bots. A shared chat would commingle client alerts and expose company activity to the shared audience. The existing unique chat ID constraint is retained and exercised with separate company integrations. |

The follow-up adds migration 20261213000003 for durable, unique Telegram dispatch claims. Directory-level recovery and live communications remain subject to the production release gates. [Telegram Bot API](https://core.telegram.org/bots/api)

All four follow-up checks passed in their focused scope on disposable Rails and PostgreSQL. Gate A passed the 60 workspace and six pending-edit checks. Gate B passed all 19 Chrome tests, including the real Rails two-editor revocation case. Company authorization and the 30 mock gateway and three recovery assertions passed. The dispatch test exercises state transitions before authorization and duplicate claim denial. Externally accepted delivery and production proxy behavior remain unverified. Independent follow-up review is required before Phase 4B.3A.

## Phase 4B.2.4.2 · Communication lock order

At published baseline 98ebb641483d23403933fb2a495540d1f813d6a6, CompanyTelegram.deliver held business, memberships, accounts and lead before authorized_destination requested the global stop, policy and integration. CommunicationGateway.dispatch! committed its outbox claim in a separate transaction, then took global stop, policy and lead. A hot lead with a verified alert destination and separately approved email can enter both paths. A gateway transaction holding the stop could therefore wait for a lead held by Telegram while Telegram waited for the stop. The source establishes the cycle. The regression exercises the corrected ordering on two real connections.

Telegram notifications now take stop, policy, business, memberships by user ID, accounts by ID, lead, then integration and the unique claim. The admin test and private-chat verification send take stop and policy before company and administrator locks. The gateway retains stop, policy and lead ordering. Configuration now takes the stop before finding or creating the policy so the absence of a policy cannot race a first policy write. Global stop takes the stop before cancellation. The [communication lock contract](SECURITY_POLICY.md#communication-control-lock-order) describes the separate outbox and notification bookkeeping transactions.

The committed claim remains the Telegram authorization boundary. Transport begins after it commits, and an existing caller transaction fails closed. A stop after this boundary cannot retract the request. Ambiguous or crashed attempts remain ineligible for automatic retry. No schema migration is required for this correction.

The two-connection PostgreSQL runner passed twice with uncached blocker observations. While gateway dispatch held the stop, policy and lead, PostgreSQL reported the Telegram session blocked on the stop row. Both mock sends then completed exactly once. In the second schedule, the gateway paused after committing its outbox claim, the other connection committed a global stop and attempted Telegram delivery, and both channels failed closed with no transport calls or Telegram claim for that attempt.

The company Telegram runner passed seven groups covering destination isolation, revocation, replay denial, the caller transaction guard and administrator test sends under the emergency stop. The communication gateway passed 30 assertions plus three separate recovery assertions. Gate A passed 60 workspace and six pending-edit checks. Gate B passed all 19 Chrome tests against the updated disposable Rails instance, including the two-editor revocation scenario. The suite used disposable data and mocked transports. Its scope is the reviewed lock inversion and stop boundary under the tested schedules. Live delivery and unrelated lock schedules remain outside this evidence. Independent review remains required before Phase 4B.3A.

## Open finding · Mock-only gateway claim versus intent revision

The independent review of efdea030723a7caffa2cd7c33a2a3da500a5ba37 approved the geographic foundation and identified a separate potential deadlock within the mock-only email gateway. The initial outbox claim calls the audit insert while the outbox row is locked. Its foreign key checks the intent. Intent revision holds the intent row before it attempts to cancel a pending outbox record. These paths take the two rows in opposite orders. The Phase 4B.2.4.2 regression covers final gateway authorization and stops, so claim-versus-revision remains unverified at runtime.

This is an availability finding for the current mock-only gateway. Before approving any live email sender, establish one effective order for intent and outbox locks including the audit foreign-key check, and verify a concurrent claim and revision on disposable PostgreSQL. Phase 4B.3A leaves this gateway code and its live-delivery veto intact. [Gateway claim and revision](https://github.com/Alexis-TechDev/huginn/blob/efdea030723a7caffa2cd7c33a2a3da500a5ba37/app/services/lead_intelligence/communication_gateway.rb) · [Gateway audit foreign key](https://github.com/Alexis-TechDev/huginn/blob/efdea030723a7caffa2cd7c33a2a3da500a5ba37/db/migrate/20261202000002_create_communication_controls.rb#L48)
