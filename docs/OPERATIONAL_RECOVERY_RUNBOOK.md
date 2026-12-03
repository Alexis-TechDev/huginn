# Operational recovery runbook

Phase 3F rehearsal: 2026-12-02–03. Operational migration remains separately approval-gated.

## Scope and custody

Never run destructive Compose commands against the original `huginn-lead-local` project. Its containers remain stopped; its volume was not mounted by this phase. The V2 recovery PostgreSQL container is `dfs1b-restore`. The running browser fixture uses `dfs1b_browser`; `huginn` is the original recovery reference and `dfs1b_checks` is the disposable regression database. They are distinct databases, not interchangeable deployment targets.

Protected backup manifest: `%LOCALAPPDATA%/DFS-Recovery/phase3f-20261202-135621-manifest.json`. Custom-format dumps and application keys are Windows CurrentUser DPAPI-encrypted outside Git. The manifest contains archive checksums and row fingerprints, not raw data. Protect this directory and the Windows profile; do not upload its contents to issue trackers. DPAPI is bound to the user's Windows recovery material: this is not a portable off-device disaster-recovery solution. Arrange an independently approved encrypted key escrow and recovery-account procedure before production.

The browser key, test-runner key and fresh rehearsal password were archived separately and round-trip checked in memory. Never print them. The restored credential field was readable without exposing its value; synthetic evidence encryption/decryption passed. This does not validate external credential freshness or portable disaster recovery.

## Backup and isolated restore

`ops/phase3f_recovery.py` records the PostgreSQL version, runs `pg_dump -Fc`, checks source table fingerprints before/after, encrypts each archive immediately, checks its DPAPI readback and restores to a new volume. It refuses to overwrite the named rehearsal container. Existing target `dfs3f-rehearsal-20261202`, volume `dfs3f-rehearsal-20261202-data`, must be preserved for evidence. Do not rerun unchanged expecting it to overwrite that rehearsal.

For a later approved rehearsal:

1. Identify the exact source database and matching PostgreSQL client/server version. Stop application writes under an approved maintenance plan; never stop the original installation implicitly.
2. Use an exclusive, new backup filename and unique container/volume names. Prefer the reviewed image digest rather than tracking a moving tag. The completed rehearsal used PostgreSQL 18.7 on both sides; no cross-major compatibility is claimed.
3. Keep dumps and keys in encrypted storage. Decrypt only in memory and pipe the custom archive to `pg_restore --single-transaction` on a fresh isolated database. No public port, application worker, scheduler, delivery credential or live service is required.
4. Compare each restored table's row count and aggregate sorted row digest to the archive inventory. Counts alone do not prove preservation. The current implementation is intended for these small local databases, not a large-data benchmarking tool.
5. Run `ops/phase3f_migrate.py` only for its explicit rehearsal host/database allowlist. It copies reviewed source/migrations into the isolated check runner, overrides the database target without printing the password, migrates, and runs `spec/phase3f_migration_check.rb`.
6. Verify retained data digests, foreign-key validation, valid/ready indexes, required uniqueness and migration versions. A deliberately failing transactional migration must roll back both its table and schema version. Never repair a failed migration by altering production rows manually.
7. Restore the corresponding application encryption key through protected environment injection before accessing encrypted evidence. Validate a known test ciphertext without logging it. Do not rotate keys during restore.
8. Keep global/business stops enabled and no workers running until separate operational approval. Stop only the rehearsal container afterward; retain the encrypted archives and volume according to approved retention.

Current source fingerprints and migrations were not changed by rehearsal. The original recovery has 82 migration rows and browser fixture 81; their restored copies have 86 and 85 respectively. Historical migration rows are retained, not fabricated to equalize counts.

## Failure and reconciliation

| Condition | Safe action |
|---|---|
| Webhook `retry` | Check signed evidence, mapping and reason using authorized IntegrationHub access; respect `retry_at`, call `process!` deliberately. No automatic retry dispatcher currently exists. |
| Altered replay/quarantine | Preserve evidence and audit; investigate identity before an authorized `reconcile!`. Never clear quarantine merely to increase throughput. |
| Missing/ambiguous mailbox match | Independently retrieve the message using an approved reader; current reader is fixture-only. Preserve sender/thread/business checks and do not infer identity from truncated webhook content. |
| Stale AI `reserved` request | Keep the same key non-replayable. Investigate process/transport outcome and budget reservation. No automated stale-reservation release exists; do not issue a new paid attempt to work around uncertainty. |
| Gateway `claimed` or `uncertain` | Do not resend. Obtain an independently verified receipt and use authorized reconciliation. Current `reconcile!` accepts reviewed mock outcomes only; real-provider reconciliation is future work. |
| Consent revoked/takeover/stop | Cancel pending automated work through existing services. Do not remove suppression or handoff flags to drain a queue. Draft-only remains a final dispatch veto. |
| Isolated Sellbird crash | Stop/restart only its own service; retain its business volume and identity. Verify network `none`, no ports, health and workspace identity before use. No native send worker may be started. |
| Migration failure | Preserve error evidence without secrets; abandon or restore only the disposable target. Correct code, rehearse again, and obtain approval before operational rollout. |

## Monitoring and retention gates

Monitor Rails response latency/errors, PostgreSQL storage and backup age, delayed-job queue age/failures, source last attempt/success/error, integration quarantine/retry age, stale AI reservations and gateway uncertain claims. Internal notification delivery is distinct from prospect sending.

Mailbox evidence expiry exists as an explicit service action (`expire!`); scheduled retention, audit retention periods, blob/attachment custody, durable disk quotas, backup offsite storage and alert thresholds are not operationally installed. Sellbird memory/tmpfs/process limits do not limit persistent volume growth. Define approved retention/quotas and test storage exhaustion before live data. Do not delete conversation history or backups ad hoc.

The Phase 3F performance harness uses disposable `dfs3f-perf-*` projects only. Its cleanup removes only those newly generated test volumes. It must never be repointed at a production Compose project.
