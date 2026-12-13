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

The automatic approval reviewer rejected the local Git write because it treated the preceding read-only review as the active instruction. The verified candidate remains in the working tree pending direct authorization for the local checkpoint commit.
