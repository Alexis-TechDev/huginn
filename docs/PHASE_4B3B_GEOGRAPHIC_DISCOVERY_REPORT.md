# Phase 4B.3B Geographic Discovery Intelligence and Enforcement

Baseline `ca8e5ceb31015ff3f57718280399f8c8ec3d95a9`.

## Entry points and persistence

| Entry point | Enforcement |
| --- | --- |
| Built-in and registered company intake | Commercial and geographic evaluations run in the shared Rails discovery path. An unscoped linked receiver uses the existing built-in classification rules. Client sources require explicit company scope. |
| Manual/internal ingestion and token-gated intake | Shared discovery path, company membership and active account recheck. |
| RSS and Atom | Snapshot before feed fetch. The lead write rechecks the authorized feed and revision. Existing pinned egress controls apply. |
| Customer source agents | Snapshot before collection. The write rechecks the company, manager role and authorized agent configuration. |
| Linked Huginn receiver | The write rechecks the receiver, active upstream and link. |
| Optional enrichment | Runs after initial qualification, and rechecks source and policy before enrichment and before applying changes. Detects lead, draft, approval and conversation changes before applying provider output. |
| Human Re-analyze | Evaluates original source evidence with the current policy and any audited correction. Requires account, membership, owner and lead-version checks; rechecks policy before applying results. Unresolved results preserve the response and approval and append a review event. |
| Inbound email and Sellbird reply webhook | Handle replies or isolated integration events. They do not run discovery or create candidate leads. |
| New geographic/search providers and discovery dashboard | Deferred. Existing providers supply candidates to the deterministic Rails qualifier. |

The write order begins with business, membership, and account, followed by any referenced source rows and the lead when applicable. Configuration writers serialize on the same business row. Provider work runs outside write transactions. A policy revision mismatch rejects the in-flight write and requires fresh work. Geographic assessment and its successful lead creation, re-analysis or correction commit together. Rejected discovery attempts do not create lead or evidence rows. Existing protected conversations, consent, approvals, takeover and delivery controls retain their prior authorization.

Migration `20261213000005` creates a company-scoped geographic decision history using a composite foreign key to the lead. No historical lead is backfilled. The source URL, named-place evidence, relevant dimension, explicitness, observation time and revision are carried into the append-only application history. Geographic order is separate from commercial score. Public catalogue points and private device coordinates are distinct. Device preview stays browser-only. Ingestion also removes supported precision coordinate-pair text patterns and rejects known coordinate fields in URLs. Free-form text scrubbing is not a general geolocation detection service.

## Verification

The additive migration applied successfully in both isolated PostgreSQL test databases.

| Check | Result |
| --- | --- |
| Phase 4B.3B Rails and PostgreSQL | 23 passed, including separate PostgreSQL connections for discovery races, a stale feed snapshot, tenant-scoped ranking and evidence, and admin configuration versus lead access. |
| Phase 4B.3A geographic policy and privacy | 20 passed. |
| Gate A | 60 workspace and six pending-edit checks passed. |
| Gate B and geographic profile | 25 Chrome tests passed, zero failed and zero skipped. This includes the existing 24 tests, the real two-editor membership revocation, and the new geographic profile rendering test. |
| Company access and profile | Both isolated Rails runners passed, including company grants, tenant restrictions, RSS and Atom. |
| Discovery and customer sources | 10 linked discovery checks passed; the customer source runner passed its HN, Page, comment, duplicate, scan and notification fixture checks. |
| Re-analyze | 16 passed, including approval preservation and invalidation, revocation, takeover and stale enrichment. |
| Mock communication gateway | 30 gateway and three recovery checks passed. |
| Source and asset checks | Ruby syntax, TypeScript, Prettier, production workspace build and Git whitespace checks passed. |

Earlier runs exposed fixtures that lacked sufficient geographic evidence or used outdated notification setup. The verified fixtures provide synthetic named places, persist their source options, and mock company Telegram delivery through its current interface. No live provider, worker, scheduler, or operational database participated in the rehearsal.

Targeted screening covered the changed files and outgoing additions for credential formats, account identities, recovery paths and database export artifacts. This is a changed-scope check. Full-history scanning and production controls are separate review items.

## Limitations and release gate

The catalogue is limited to its documented fixture coverage. Wider coverage, exact administrative geometry, and real-device geolocation behavior remain unverified. Unknown or unresolved interpretations can require human review. Explicit location statements attest to what a source says; they are not independent proof of physical presence. Geographic ranking does not grant communication permission. The separate mock email gateway lock-order finding remains a blocker for live email. Any operational migration requires a separately authorized rollout and recovery rehearsal.

Independent review should focus on evidence interpretation, coverage and exclusion precedence, the business-lock revision check, existing source and lead permissions, protected drafts, and migration constraints. Phase 4B.3C remains deferred.
