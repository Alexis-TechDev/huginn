# Release gates after Phase 3F

Phase 4B.3B.2 requires focused independent review of semantic admission, remote authorization and audit history before publication and Phase 4B.3C. Validate false acceptances and false rejections with independent holdout examples and verify rejection through the shared discovery path. A successful synthetic rehearsal does not authorize paid interpretation, operational changes or live delivery.


Phase 4B.3B requires disposable PostgreSQL migration rehearsal and concurrency checks, existing Gates A and B, privacy screening, and an independent review of geographic matching, tenant isolation and stale-write prevention. Operational migration requires separate approval. Reviewers should retest real-device location behavior before any device-location rollout. The mock email gateway lock-order finding remains open and blocks live email delivery.

Phase 4B.2.4 requires independent verification of all five review findings and Gates A and B before Phase 4B.3A. Operational migration requires a verified backup, rehearsal, recovery verification and owner authorization. Live Telegram, paid AI or geographic providers, live financial gateways and prospect delivery require their own activation approvals and integration checks. Geographic privacy, subscription enforcement and independent financial settlement review remain release gates for the respective phases.

Date: 2026-12-03. Passing a synthetic test does not authorize live services.

| Gate | Evidence/status | Required next action |
|---|---|---|
| Recovery/migrations | Three protected dumps restored; pending migrations rehearsed on separate volume; existing rows unchanged; failure rollback passed | Owner review before operational migration. Portable key escrow/offsite restoration still required. |
| CRM and business boundaries | Consolidated 19 processes / 235 PASS groups; both-business composition and existing negative isolation tests | Preserve server-side authorization in future frontend APIs. |
| Communication | Mock-only, manual approval, exact revisions, final vetoes and no-retry uncertainty tested | No live adapter, live receipt, autonomous mode or prospect sending authorized. |
| Sellbird | Pinned isolated image; earlier workspace/send-denial evidence reused; current two-service health, crash/restart and Rails availability passed | Keep network deny; review any future relay/knowledge/mailbox bridge separately. |
| Egress enforcement | Custom source and Telegram clients now honor shared proxy helper; no-socket test passed | Review all protocols and host egress before AI gets any network tool. Generic Huginn owner tools are not a business-isolated AI sandbox. |
| Secret scanning | 1,034 tracked files pattern-triaged; four documentation placeholders only | Approved Gitleaks full tree/history scan outstanding; no comprehensive clean bill claimed. |
| Dependencies/containers | Saved Sellbird Scout report: 19 high, zero critical in high/critical-only scope | Triage reachability and fixes; rebuild pinned image through review. Rails scan blocked by Scout login; PostgreSQL/full lockfile advisories remain unverified. No scanner installed or login changed. |
| Security review | Focused baseline Codex Security scan completed; proxy defect reproduced and patched | Not an independent penetration test. Re-review future capabilities and high-risk changes. |
| Reliability | Small serial request sample passed; one isolated service kill/restart did not interrupt Rails | Historical >30s sign-in timeout not reproduced or conclusively explained; load/failover/disk exhaustion untested. |
| Operational monitoring | Health/history primitives exist | Install and verify retention, quotas, stale-work diagnostics, backup alerts and reviewed reconciliation workflows before live scale. |
| UI/backend integration | Existing Rails CRM functional; new service foundations tested | Frontend architecture review permitted; missing service bridges must not be presented as operational. |
| Distribution | Sellbird remains pinned AGPL-derived separate service | Resolve source availability/notices and applicable distribution/network obligations before distribution; no legal conclusion from sandbox testing. |

No Phase 4 code, operational migration, deployment, paid AI request, real mailbox connection or prospect message is approved by this report. Recommend accepting Phase 3F evidence for bounded Phase 4 planning while keeping production and autonomous-operation gates closed.
