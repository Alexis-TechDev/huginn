# Phase 1B recovery report

**Review date:** 1 December 2026, Africa/Lagos. **Branch:** `dfs-intelligence-v2`. The recovered Rails application passed the isolated rehearsal. The original installation remains authoritative. The owner’s next decision is whether to proceed to a separate Sellbird evaluation.

## Backup and restore evidence

The original web, worker and database containers were stopped. Docker identified `huginn-lead-local_postgres-data` mounted at `/var/lib/postgresql` in the original configuration. The offline cluster reported major version 18. Its own image (`eb63372c1e05`) provided PostgreSQL and pg_dump **18.7**. The source mount was read-only during inspection and copying. The only database started from those files ran on a disposable RAM copy with networking disabled. PostgreSQL recovered the copy before the logical dump.

| Item | Verified result |
|---|---|
| Backup | PostgreSQL custom-format archive, encrypted outside both checkouts under Windows CurrentUser DPAPI. The encrypted file is `%LOCALAPPDATA%\DFS-Recovery\huginn-20261130-phase1b.dump.dpapi`, 95,574 bytes. |
| SHA-256 of decrypted pg_dump archive | `2557719A5F6DB14FA5388E38D70954245ED0325F9BD2AC8BB834FE0F0F48CDA7` |
| SHA-256 of encrypted file, rechecked 1 December | `250D82046B366B5926542DA4309AB396B5A9F9E4EA53AE24A050B93D2B0F8848` |
| Restore | Read the encrypted file back, decrypted in memory under the same account and streamed it into pg_restore 18.7 with `--exit-on-error --single-transaction --no-owner`. Target database `huginn` on independent volume `dfs1b-restore-20261130`. |
| Reconciliation | All **20 public tables** matched by count and by aggregate of ordered row-content hashes on the snapshot and restore, before tests. These were consistency checks. Only aggregate counts are reported. |
| Integrity | Seven validated foreign keys, zero invalid indexes, pg_amcheck with heap/index cross-checks passed on the restored database. Rails checked selected lead, membership, alert, conversation, event and credential associations for orphans. No pending migrations. |
| Credential | One populated Huginn credential. A read-only Rails check confirmed model readability, byte-equivalent stored value and a resolvable reference for the enabled comments agent. The recovered UserCredential model stores this field directly. There is no application-level decryption operation for this field. DPAPI decryption of the backup itself was verified. |
| Isolation and final state | Rails test clients and PostgreSQL used an internal network. No scheduler or worker daemon ran. A temporary loopback relay served a **separate synthetic database** for browser tests. All rehearsal containers and the relay were stopped. Original containers stayed stopped. |

### Data reconciled

| Tables | Rows at backup |
|---|---|
| users / user_credentials / services | 1 / 1 / 0 |
| agents / agent_logs / events / links / control_links | 23 / 51 / 81 / 6 / 0 |
| scenarios / scenario_memberships / delayed_jobs | 0 / 0 / 0 |
| lead_intelligence_businesses / memberships / sources | 2 / 2 / 2 |
| lead_intelligence_leads / alert_deliveries / reminders / lead_conversation_entries | 7 / 5 / 0 / 1 |
| schema_migrations / ar_internal_metadata | 82 / 1 |

### Operator recovery procedure

1. Record the original container image ID, volume identity, cluster major and current state. Only take an offline file copy when the cluster is stopped, there are no other writers, and tablespaces/symlinks have been accounted for. Mount the source read-only. Copy its contents preserving ownership/modes into fresh scratch storage. Start a compatible server on the **copy**. The rehearsal used tmpfs, removed a potential stale PID file on that copy only, and waited for pg_isready.
2. From the recovered copy use `pg_dump --no-password -Fc -U huginn -d huginn`. Check the exit status and archive signature. Capture binary stdout without text conversion. On Windows the rehearsal hashed the bytes, called `ProtectedData.Protect(bytes, null, CurrentUser)` and wrote with `FileMode.CreateNew` to prevent overwrite. Verify both hashes. The original backup script is also available for an already-running installation with an approved encrypted destination; its custom-format output requires separate at-rest protection.
3. Start an **empty** PostgreSQL 18 instance on a fresh named volume, private network, no public port, and with an appropriate target role. Verify the target database is empty and distinct from the original. Do not attach application workers. Under the backing-up Windows account call `ProtectedData.Unprotect(encryptedBytes, null, CurrentUser)`, compare the plaintext hash above and stream the binary result to `docker exec -i <isolated-container> pg_restore --exit-on-error --single-transaction --no-owner -U huginn -d huginn`. Reject any nonzero exit.
4. Compare all table counts, sorted per-row digests, migration versions, indexes, foreign keys and model associations. Check a stored credential through the model without printing its value. Keep the verified reference DB separate from test DBs. Use synthetic accounts and blocked external transports. Stop the test clients, relay and database after verification.
5. This archive covers the application database. Preserve cluster roles, deployment configuration, application signing keys and provider settings separately in approved secret storage. Same-account recovery was demonstrated. Off-host recovery, recovery after loss of the Windows profile and retention rotation still need an owner-approved key/backup plan. Treat the stopped restored volume as sensitive.

## Migration and source inventory

The [Phase 1 reconciliation appendix](PHASE_1_EXISTING_SYSTEM_AUDIT.md#file-reconciliation-appendix) lists the exact 89 original-only and 11 shared differing paths. All 100 were accounted for. Classification by path was 63 application/UI, 7 migrations, 7 operations/configuration, 11 test/fixture, 6 brand assets and 6 documentation. The shipped PNG icon variants are runtime assets. No build caches, local environment files, database dumps, chat IDs, credentials or customer exports were staged. The additional recovery test helper substitutes a structured Ollama transport response inside the test process.

| Migration version | Recovered purpose |
|---|---|
| `20261121000000` | Initial leads and public source persistence |
| `20261121000001` | Businesses and memberships |
| `20261121000004` | Analysis and alert state |
| `20261121000005` | Command Centre CRM fields |
| `20261121000006` | Follow-up delivery records |
| `20261121000007` | Per-channel internal alert delivery records |
| `20261123000000` | Conversation entries and outreach state |

The 11 shared changes cover keyless local inference and sanitized errors, RSS/website monitoring, user associations, login/layout/navigation, route selection, log filtering and business seeding. Restored runtime features include the two business pipelines, source evidence and scoring, scheduled discovery, Facebook authorization guard, Ollama fallback, idempotent alerts, follow-ups, email draft approval, suppression, human takeover and upstream Huginn navigation. The new Compose default project and image are `dfs-intelligence-v2-local` to prevent collisions with the original stack.

The UI checkpoint at `17233d2` was reviewed separately. Nineteen of its 34 files match the original tree, including brand assets. Fifteen differ, including the pipeline, controller, layout, scripts and tests. The import uses the installed versions with subsequent CRM and health fixes. The historical UI checkpoint and its captures remain recoverable independently.

## Test evidence and fixes

- **10/10 Docker regression scripts passed** on a disposable copy of the restore. The final run covered `customer_source`, `customer_intent`, `lead_discovery`, `feed_scanner`, `lead_alert`, `follow_up`, `property_operations`, `outreach`, `ollama_lead` and `live_operations`. The two Ollama-dependent checks used `RECOVERY_CHECK=<name> bundle exec rails runner spec/recovery_ollama_replay.rb`. Other checks used `bundle exec rails runner spec/<name>_docker_check.rb`. Transport substitution preserves locking, score/grounding validation, database writes and deduplication. Actual inference latency and external delivery were outside this rehearsal.
- **294 Rails examples passed, zero failures.** On a separate database with `RAILS_ENV=test`, RSpec ran user credentials and Agents controller (70), OpenAI-compatible agent, RSS and Website agents (220), and admin/default scenario seeding (4). The broader Huginn suite was not run. A read-only spec mount prevented writing RSpec's optional status cache.
- **Browser smoke passed.** The bundled browser reached branded sign-in, authenticated a synthetic reviewer, landed on Lead overview, switched to Alexis Prime Properties and opened Pipeline, Live Discovery, Approvals and Huginn Agents. The browser used a separate freshly migrated fixture DB. This was functional navigation coverage, without a responsive visual comparison.
- **Controls exercised.** Tests covered business-scoped access/export and handoff, persistence, qualifications, duplicate replays, successful empty Facebook reads, simulated Telegram and SMTP, per-reviewer reminders, approved email, consent withdrawal, takeover and suppression. The restored comments source retained Page authorization metadata. Provider tests used mocks. No live Meta scan, prospect contact, paid model call or external delivery occurred.
- **Fixes and harness issues.** The discovery notification test originally inherited a sender setting. It now supplies an explicit fixture sender. The operations replay formerly depended on a specific customer URL and now uses synthetic text. Local delivery identifiers were removed from the recovered operations guide. Combined fresh migration and seed initially used stale User columns and failed at invitation_code assignment. Reloading model column information before seeding fixed it; a clean combined run passed. An initial SQL stdin wrapper and an RSpec shell brace-expansion invocation were corrected and rerun. The isolated browser relay resolved a loopback access issue without giving the application external network access.

## Reviewable commits

| Commit | Scope |
|---|---|
| `a3ad9ed8` | Phase 1 audit and preservation inventory |
| `02b9db2e` | CRM tables, business memberships and seed recovery |
| `62005d26` | Collectors, local analysis, communication services and jobs |
| `ff71e5ba` | Rails Command Centre, branding and Huginn navigation |
| `73256993` | Docker regressions, recovery transport fixture, Compose and operator documentation |

## Remaining risks and next decision

The existing credential storage model makes access to PostgreSQL volumes, dumps and Docker administration sensitive. Scope those privileges and review at-rest encryption and key custody before deployment. The recovery test image used the locally cached application image with recovered source overlaid. An independent cold build, full upstream suite, off-host restore, responsive UI regression and operational monitoring remain release gates. Provider grants and external health can change independently of a successful database recovery.

Keep Rails as system of record and Huginn as discovery/scheduling authority. After owner review, evaluate Sellbird in a separate sandbox using synthetic workspaces and mocked transports. Verify the exact upstream version, license obligations, cost, tenant separation and API coverage. Require stable external IDs, replay-safe reconciliation, approval, opt-out, stop and takeover contracts before granting send authority. The React/TypeScript/Tailwind compatibility review is separate. No Sellbird service, frontend rewrite, Supabase migration or production deployment was introduced.
