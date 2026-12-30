# R0-REC-C · Isolated business data recovery and ownership reconciliation

30 December 2026 · **PASS for isolated data recovery and the tested read paths. Operational cutover remains BLOCKED.**

Both original businesses and all seven leads are available on the recovered branch in a separate PostgreSQL working copy. The three source databases matched their backup inventories at the final check. Port 18424 still serves the existing R7 installation. No data was written back to that installation.

This record follows the owner's specific REC-C authorization for backup, isolated restore, ownership reconciliation and verification. Broader consolidation in the [REC-A plan](REVENUEOS_R0_REC_A_RECOVERY_PLAN.md) remains proposed. See the [REC-B findings](REVENUEOS_R0_REC_B_VERIFICATION.md) for the original discrepancy and outstanding functional failures.

## Backup and restore evidence

The new private folder is `%LOCALAPPDATA%\DFS-Recovery\dfs-recc-20261230-082842-6f84`. Keep the entire folder private and outside Git. The three archives use the database names below followed by `.dump.dpapi`. The manifest records plaintext and encrypted digests, sizes, row inventories, versions and source identity. It does not contain dump contents.

| Database | Custom archive bytes before encryption | Public tables | Versions | Verified restore |
| --- | ---: | ---: | ---: | --- |
| `dfs_local` | 528,334 | 91 | 110 | Matched |
| `dfs_local_pre_r7_20261229` | 194,059 | 38 | 87 | Matched |
| `dfs_local_rollback_4b23` | 176,145 | 38 | 87 | Matched |

- Used the [operational runbook](../OPERATIONAL_RECOVERY_RUNBOOK.md) and the local [recovery helper](../../ops/phase3f_recovery.py) for protected I/O. The existing script entry point was not run. Its historical targets and keys were untouched.
- Source was `dfs-local-persistent-pg` on PostgreSQL 18.7. Used `pg_dump -Fc` with default transaction read-only enabled. Each source was inventoried before and after its dump and again after recovery. No maintenance interruption or coordinated cross-database snapshot was taken. Each archive represents its own consistent point in time.
- Windows CurrentUser DPAPI encrypted each dump in memory before file creation. Readback, SHA-256, `pg_restore --list` and actual restoration were verified. Plaintext archives were never saved to disk. Windows profile custody is required. These are local logical backups. Off-device recovery, application encryption keys, PostgreSQL cluster roles and provider access are outside their scope.
- The first restore encountered a missing server role and rolled back. The target had zero public tables afterward. Restored each encrypted archive by memory pipe with `pg_restore --single-transaction --exit-on-error --no-owner --no-privileges`. ACLs and operational database principals were not applied. Original archive metadata remains preserved. Database object ownership in the rehearsal belongs to the isolated restore role. Application user identities and memberships were preserved as records.
- Verified all 167 public table instances by count and SHA-256 aggregate of sorted per-row JSON digests, plus migration lists and public sequence names and last values. No invalid or unready indexes or unvalidated constraints were reported on the three restores. No source row, credential, password, lead text or user identifier is reproduced here.

## Ownership decision

**Preserve the pre-R7 ownership map in the working copy.** No account was created, merged, promoted or reassigned. Comparing the 38 historical table inventories showed differences in just two tables, users and memberships. The extra identity is consistent with the prior [multi-company consolidation report](../PHASE_4B23_MULTI_COMPANY_CONSOLIDATION_REPORT.md).

| Identity | Reconciled evidence | Disposition |
| --- | --- | --- |
| Original administrator | Same user ID, creation timestamp and normalized username in all three copies. Pre-R7 normalized email matches active R7. The older rollback email differs. Both earlier copies retain identical owner membership keys, roles and IDs. | Keep the pre-R7 identity and both owner memberships. Preserve the older email history only in its own copy. |
| Additional DevForge owner | Separate enabled, non-administrator identity in pre-R7. One owner membership, no owned leads, agents, sources or reviewer assignments. | Keep the historical DevForge-only scope in isolation. Current entitlement to live access still requires owner review. |
| Current R7 platform administration | The active platform role links to the sole active-database user, matching the original administrator's identity fields. No DFS memberships there. | Preserve the R7 backup independently. No platform role, MFA record or later schema was imported into the older application. |

The original administrator owns six DevForge leads, one Properties lead, two sources and 23 agents. Both workspace memberships are present. All seven lead and both source ownership links resolved. No stale assigned reviewer was found. The single conversation entry and five alert delivery rows join to retained leads. All 81 events and six agent links resolve. No authority to contact a lead follows from this restoration.

## Working restore and recovery boundary

- Branch `codex/dfs-intelligence-v2-r0-rec-a`, HEAD `ec4dbfde53aca9ad780b61167f35757ec252a221`. Rails loaded a tracked export at `/tmp/rec`. The 51 recovered templates matched the recovery worktree byte for byte. Master remains at `2efb36f190960dc939fa3b4711fecc9b928d5aac`.
- Created a second PostgreSQL cluster for working database `dfs_recc_working`. Verified all 38 pre-R7 tables, versions and sequence state again before migration. The network-disabled verification cluster retained all three original restores separately.
- Guarded the exact Rails root, test environment, database host, database name, global communication stop and pending version set. Applied only `20261213000001` through `20261213000005` via Rails migration context. No seed or R7 migration ran. On failure the recovery path is a fresh verified clone from the sealed source, with the prior volume retained.
- The five migrations added eight empty tables for company Telegram, AI grants and geography. Of the 38 original tables, only `schema_migrations` and `ar_internal_metadata` changed. Every one of the 36 original application tables retained its row digest. The result has 46 public tables, 92 migration versions, 150 public indexes including 89 unique indexes, 50 foreign keys in the catalog check, zero invalid or unready indexes and zero unvalidated constraints.
- Restored database files contain sensitive information in native PostgreSQL storage. The Docker volumes do not inherit DPAPI protection from the archives. No port was published. Only the isolated application and working PostgreSQL shared the new internal network. No worker, scheduler, delivery service or web listener was started.

## Functional verification

The in-process Rails runner used read-only PostgreSQL connections, test mail and job adapters, request forgery protection, local Graphviz and test-only Warden identity injection without stored sessions or login callbacks. Responses were checked in memory. The CSV check did not write a CSV file. The test used the existing local runtime bundle qualified in REC-B, which differs from the recovered lockfile in eight gems. No dependency changes were made.

| Read paths | Before restart | After restart |
| --- | ---: | ---: |
| Sign-in form, root, workspace, agents, events, jobs, scenarios, services, diagram, admin companies and users, agent logs | 12/12 | 12/12 |
| DevForge, ten CRM sections, overview, list, board, CSV and six legacy and six JSON profiles | 26/26 | 26/26 |
| Properties, same sections and four summaries plus one legacy and one JSON profile | 16/16 | 16/16 |
| Additional owner's scoped reads and expected denials for Properties, administration and unassigned lead | 7/7 | 7/7 |
| **Total** | **61/61** | **61/61** |

The JSON checks matched record IDs, evidence, CRM versions and scoped links. Export checks matched source URLs and business membership. The additional owner saw only DevForge and no unassigned records. The global communication stop remained enabled. Neither pass queued work or delivered mail. The working inventory, including sequence values, stayed identical after the probes, a controlled restart of the working database only, and the repeated probes.

Actual password sign-in, session recovery, write operations on the recovered records, production keys, credential usability, worker schedules, outbound integrations and live vendor behavior remain unverified. Prior synthetic browser results belong to REC-B. Its single model failure, four legacy script failures and exact-lock qualification remain open.

## Custody and stop point

All new Docker resources use prefix `dfs-recc-20261230-082842-6f84`. The network `-private` and volumes `-verify-data` and `-pg-data` are retained. The verification and working PostgreSQL containers exited cleanly with code 0. The idle Rails container exited 137 during the requested stop after both successful test processes finished. No existing container was stopped, started or changed. The original R7 web, loopback and database remained running.

| Private evidence file | SHA-256 |
| --- | --- |
| `backup-manifest.json` | `da34de3f373aef6ef064c13b85e78575a1c419c6b44454451267530b99ae3107` |
| `verification-receipt.json` | `be7f4d98e169ca88e92c95411e1d12f5f02d0a59c4637640dddf170fd8dc0d9d` |

The receipt inventories 24 files including the encrypted dumps, verification summaries, protected rehearsal database access material and the read-only probe body. Protect the folder, Windows recovery profile and local Docker environment together.

Only this report and [project progress](../PROJECT_PROGRESS.md) were written in the recovery checkout for REC-C. Existing REC-A and REC-B work remains uncommitted. No change to master, repository source, tests, configuration, dependencies or tracked migrations. No commit, push, cutover, live delivery or external expenditure.

**Owner review required before operational use.** Confirm current access for the additional owner, retain the separate R7 platform controls, establish portable key and backup custody, and resolve the outstanding compatibility and release checks before considering a separately authorized transition. The [decision register](../revenueos/DECISIONS_AND_BLOCKERS.md) and [release gates](../RELEASE_GATES.md) remain in force. R0-SEC-F.2C-R2 remains BLOCKED. Security acceptance, publication and deployment remain on HOLD.
