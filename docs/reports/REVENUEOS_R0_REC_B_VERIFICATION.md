# R0-REC-B · Huginn and DFS recovery verification

30 December 2026 · local engineering evidence · **BLOCKED for operational recovery**

The recovered code can serve both pilots with synthetic records. The local service at port 18424 still uses a later image and an empty DFS workspace dataset. Two earlier databases retain matching business and lead data. **Keep all three databases and the original installation intact.** Switching a branch cannot restore these records. This review establishes neither when the active dataset changed nor who changed it.

## Scope and safeguards

- Worktree `dfs-intelligence-v2-r0-rec-a` on `codex/dfs-intelligence-v2-r0-rec-a`, HEAD `ec4dbfde53aca9ad780b61167f35757ec252a221`. No source differences from `1815785614230f29563a14bae35a8ac5877937b4` in app, db, config, public, spec, frontend or dependency locks.
- Master and its local preservation ref remain at `2efb36f190960dc939fa3b4711fecc9b928d5aac`, two commits ahead of the local origin/master tracking ref. See [REC-A](REVENUEOS_R0_REC_A_RECOVERY_PLAN.md) for Git custody. The existing Git bundle does not protect PostgreSQL data.
- Existing services were inventoried with Docker list, inspect, process and file checks. Local port 18424 accepted TCP. No operational sign-in, write, job run, configuration change, volume mount, restart, data export or restore was performed. A listening port does not establish successful authenticated use.
- Existing PostgreSQL reads used `docker exec` with `PGOPTIONS=-c default_transaction_read_only=on -c statement_timeout=6000` (7000 for comparisons) and `psql -X -w -v ON_ERROR_STOP=1 -At`. Read-only mode returned on. Compared exact counts, schema versions, joins and database-side equality fingerprints. No row contents, credentials or connection strings are included. Counts are observations across separate queries, not an atomic cross-database backup.
- Owner approved separate synthetic databases and containers. Only generated fixtures and repository test data entered this environment. No live delivery, provider activation, paid calls, installation, lock changes, migrations on existing installations or release work. Additional expenditure $0.

## What Docker is serving

| Local component | Observed state | Consequence |
| --- | --- | --- |
| `dfs-local-persistent-web` | Running `dfs-local-persistent-web:r7-master-20261229` in production mode from `/app`, no source bind mount | Routes and application controller match master after CRLF normalization. The two sampled source files differ from the recovery checkout. |
| `dfs-local-persistent-loopback` and `dfs-local-persistent-pg` | Running, loopback `127.0.0.1:18424`, internal `dfs-local-persistent-private` network. PostgreSQL 18.7 on `dfs-local-persistent-data` | Web configuration selects `dfs_local`. Both preserved data candidates share this server and physical volume. One volume failure can affect all of them. |
| `huginn-lead-local-{web,worker,postgres}-1` and `dfs1b-snapshot` | Stopped, exit 255. Original volume `huginn-lead-local_postgres-data` still listed | No original login, data contents, volume integrity or restart verified. Exit codes alone do not establish the cause. |
| `dfs-revenueos-postgres-1` and `dfs-revenueos-redis-1` | Separate stopped stack, exit 255. `dfs-revenueos_pgdata` exists | No running API container for this stack observed. Its records remain uninspected. |
| `dfs1b-restore-20261130` and `dfs3f-rehearsal-20261202-data` | Volumes listed, no running restore container observed | Preserved in place. Historical rehearsal evidence alone cannot demonstrate current recoverability. |

The active image has **0 of 51** restored template paths. The isolated recovered Rails tree has **51 of 51** with byte-identical SHA-256 results against the recovered worktree. The active image has a compiled workspace JavaScript file. No claim about full image equivalence follows from sampled source or lockfile comparisons.

### Operational data

| Metric | Active `dfs_local` | `dfs_local_pre_r7_20261229` | `dfs_local_rollback_4b23` |
| --- | ---: | ---: | ---: |
| Public tables / recorded migrations | 91 / 110 | 38 / 87 | 38 / 87 |
| Users / businesses / memberships | 1 / 0 / 0 | 2 / 2 / 3 | 1 / 2 / 2 |
| DevForge leads / Properties leads | 0 / 0 | 6 / 1 | 6 / 1 |
| Sources / conversation entries / alert deliveries | 0 / 0 / 0 | 2 / 1 / 5 | 2 / 1 / 5 |
| Agents / links / events / agent logs | 23 / 6 / 81 / 51 | 23 / 6 / 81 / 51 | 23 / 6 / 81 / 51 |
| Scenarios / services / credential records | 0 / 0 / 1 | 0 / 0 / 1 | 0 / 0 / 1 |
| Reminders / communication intents / outbox | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 |
| Global communication stop | On | On | On |

- **Recovery evidence.** Sorted whole-row fingerprints matched between both earlier copies for businesses, sources, leads, conversation entries and alert deliveries. All seven leads have distinct fingerprints and nonempty source URLs, with one distinct owner and valid user, business and membership joins. The conversation joins to a lead. Both companies are active with one enabled source each. DevForge holds the conversation and five alert delivery rows. No approved-at timestamps were present on those seven leads. Do not infer contact permission or delivery success from these counts.
- **Ownership conflict.** Pre-R7 has two owner memberships for DevForge and one for Properties. Rollback has one for each. Confirm the extra identity and its entitlement before carrying forward access. Neither copy is an approved restore target. The `preview_import` and `dfs_preview_snapshot_4b23` databases each record 86 versions, two businesses, three memberships and zero leads.
- **Huginn continuity.** Agent, link, event, log and credential table fingerprints matched across the three main copies. All 23 active-database agent rows link to a user and all 81 events link to an agent. Twenty agents have both disabled and deactivated flags off, 15 also have a schedule other than empty or never. Last recorded check and receive dates were 24 November 2026. No separate running worker or scheduler was observed, and delayed jobs were empty. Scheduled execution remains unverified.
- **Schema divergence.** Recovery uses 91 regular migrations plus native JSON version `20260403000000`, through `20261213000005`. The earlier copies lack the five December 13 versions for company Telegram, AI grants, Telegram claims, geographic policy and decisions. Active has all 92 plus `20261229000001` through `20261229000018`. Sampled agent memory is JSONB in active and synthetic databases. Active has 382 public indexes and no unvalidated foreign keys in the catalog query. This does not prove data compatibility.
- **Later work exists.** Exact counts across 91 active tables found zero customer accounts, account memberships, subscriptions, plans, financial ledger records, campaigns and deals. There is no populated business-to-account mapping to recover there. Platform administration has one role, one MFA credential record and 17 audit events. The cache has one entry. Preserve these records separately from the missing pilot data. The later account migration adds a nullable reference. Migration history cannot establish whether a backfill ran or how the pilot data disappeared.

## Functional evidence from isolated recovery

A tracked-file export of recovery HEAD ran at `/tmp/rec`. The Windows test folder used the existing local Node modules through a junction. `npm ls --depth=0` reported installed packages. No package download was required. The isolated PostgreSQL alias `dfs423-test-pg` points solely to the new instance on the internal test network.

**Backend qualification.** Frozen `bundle check` against the recovered lock failed in both available test images tried. The Gemfile matched after line-ending normalization. To test application behavior, the runner selected the image's existing `/app/Gemfile` and frozen bundle with the recovered Rails root verified as `/tmp/rec`. Ruby 4.0.10, Rails 8.1.4.1 and PostgreSQL 18 were used. All backend results below are conditional on this environment. No exact-lock backend pass is claimed.

| Gem | Recovered lock | Test image |
| --- | --- | --- |
| action_text-trix | 2.1.20 | 2.1.19 |
| addressable | 2.10.0 | 2.9.2 |
| crass | 1.0.10 | 1.0.8 |
| puma | 8.0.4 | 8.0.3 |
| rack | 3.2.9 | 3.2.8 |
| rack-protection | 4.2.2 | 4.2.1 |
| websocket-driver | 0.9.2 | 0.8.2 |
| websocket-extensions | 0.2.0 | 0.1.5 |

### Checks and outcomes

| Check | Result | Coverage and limits |
| --- | --- | --- |
| `npm run typecheck:workspace`, `lint:workspace`, `build:workspace` | Passed | TypeScript, Prettier and production asset compilation in the temporary folder. |
| `npm run test:workspace -- workspace.spec.ts --output=.tmp/with-brand --workers=2 --reporter=dot` | 19/19 passed | First scratch export omitted the brand icon, causing eight failures. Repeated with recovered brand assets. Includes legacy stage behavior, 390/768/1440px, keyboard and accessibility assertions. |
| Playwright `workspace-rails.spec.ts` and `geographic-rails.spec.ts`, one worker | 7/7 passed | Loopback-only Puma at 18526. Sign-in, pilot switching, scoped links, CRM edits, sign-out, geographic settings and simulated device/provider behavior. Optional container-triggered membership removal and that concurrent draft branch were skipped to preserve fixtures. |
| `bundle exec ruby bin/rails db:migrate` | Passed in a fresh test database | Started empty. 92 versions, 46 public tables, 150 public indexes and zero unvalidated foreign keys. No operational rows restored. |
| `bundle exec rspec --seed 1815` for 12 files below | 269/270 passed | First run with loopback IP had two failures. Repeating with the expected `DOMAIN=localhost` cleared URL formatting. One model assertion remains open. |
| Synthetic administrator session, authenticated GET probe | 55/55 HTTP 200 after local renderer selection | 53 first passed, two diagram renderers attempted an external chart fallback blocked by isolation. A separate Warden probe hit a session serialization error. Repeated all 55 through Devise with `USE_GRAPHVIZ_DOT=/usr/bin/dot`, including inline SVG assertions on both diagrams. No permanent setting changed. |
| `phase4a_workspace_docker_check.rb` | Passed | Synthetic Rails session, both businesses, version conflicts, opt-out handling, scoped edits, reviewer changes and sign-out. Request forgery protection enabled in this test process. |
| `lead_discovery_docker_check.rb` | 10 passed | `LEAD_DISCOVERY_SAMPLE=spec/data_fixtures/lead_discovery_sample.xml`, RSS, duplicate handling, provider failure and fallback fixtures. |
| `customer_source_docker_check.rb` | Passed on rerun | Test mode initially omitted a form token. Enabling request forgery protection in the test process exercised source health, filtering, duplicate handling and eligible queueing. |
| `revenueos_geographic_admission_check.rb` | 47 assertions passed | Ran the first transaction separately, then all assertion blocks through the final race, omitting the terminal fixture cleanup. Includes duplicate intake and source deactivation. Independent holdout review remains open. |
| `follow_up_docker_check.rb` | Passed | Due dates, replay suppression, rescheduling, converted leads, reviewer routing, retry and uncertain outcome. |
| `communication_gateway_docker_check.rb` | 30 passed plus two second-process checks | Mock approval, stale envelope, durable claims, interrupted delivery, no resend and cancellation. Recovery assertions ran without the cleanup block. Synthetic global stop confirmed on afterward, zero claimed rows. |
| Custom current company notification probe | Three passed | Synthetic verified destination and in-process mock. Repeated reminder, alert and handoff each delivered once to the mock. The temporary change to the synthetic stop was reversed. No external delivery. |

Rails runner checks used `bundle exec ruby bin/rails runner` with test-only setup where indicated. The RSpec selection covered controllers for agents, agent dry runs, events, jobs, logs, scenarios, scenario imports, services and user credentials, plus agent, event and scenario models. RSpec used a separate database created from the empty migrated synthetic schema. These are selected regressions. Provider credentials, real schedules, real-device location, external APIs, email, Telegram, AI models, Sellbird, billing, payments, full background processing and every possible agent subtype remain unverified.

### Open failures

1. **Agent request memory.** [Agent model example](../../spec/models/agent_spec.rb) at line 1019 expects `text/html` after a web request. Reload returned a structured MIME object. Reproduced twice in the selected suite and once in an additional fresh database. That additional database still had JSONB agent memory, so the cause remains unisolated. Recheck serialization and downstream consumers under the locked bundle before changing persistence.
2. **Scoring contract.** [Customer intent](../../spec/customer_intent_docker_check.rb) stopped at line 72 after 39 earlier checks. Port Harcourt and Accra property requests both scored 65 instead of a ten-point difference. [Property operations](../../spec/property_operations_docker_check.rb) reached line 17 after successful single-event and health assertions. Its notice scored 65 versus the expected 75. Later assertions in both scripts were not reached. The [classifier](../../app/services/lead_intelligence/classifier.rb) uses request and urgency levels. Separate geographic admission checks passed. Confirm whether ranking should incorporate an additional location weight before changing either tests or scoring. Preserve the unresolved RevenueOS rubric.
3. **Legacy alert script.** [Lead alert](../../spec/lead_alert_docker_check.rb) passes `providers:` to [Discovery.ingest](../../app/services/lead_intelligence/discovery.rb), which rejects it. The script cannot establish the old dual-delivery and timeout claims.
4. **Legacy handoff script.** [Outreach](../../spec/outreach_docker_check.rb) failed at line 55. It invokes [HandoffNotificationJob](../../app/jobs/handoff_notification_job.rb) without the required company snapshot and expects the former shared destination. The current mock path passed. Subsequent inbound replay checks in this script remain unverified. Keep scoped authorization in place.

## Restored workflow parity for owner review

Proposed ownership and fallback below are review recommendations. The GET probe used synthetic administrator access. HTTP success verifies rendering or response generation, not the right to expose a control to another role. No replacement or cutover is accepted.

| Recovered surface | Suggested operator | Evidence and remaining gap | Fallback pending parity |
| --- | --- | --- | --- |
| Agents (20 views) | Platform operator | `/agents`, new, show, edit, per-agent logs and events rendered. Selected controller and dry-run specs passed. Live run and individual provider panels unverified. | Retain original agent controls and inspect the MIME discrepancy. |
| Scenarios (8) | Platform operator | List, new, show, edit, share, export and import form rendered. Controller specs covered scenarios and imports. External sharing and real activation untested. | Keep native editor and import preview. |
| Events, logs, jobs, services, diagrams (6) | Platform operator | Event list/detail, jobs and services rendered. Global and scenario diagrams worked locally with Graphviz. Worker execution and real service authorization remain open. | Keep native operations routes. Require offline diagram rendering. |
| Credentials (4) | Authorized integration operator | List and new rendered. Selected controller examples passed. No live value, rotation or external validity check. | Retain restricted native management. |
| Command Centre and lead intelligence (13) | Workspace owner or authorized reviewer | Root, Overview, Pipeline, Workflows, Discovery, Intelligence, Approvals, Followups, Notifications, Analytics and Settings returned 200 for both pilots. Lead details, CSV, workspace overview, JSON lists and profiles responded. Admin company and user lists rendered. | Keep original CRM alongside opt-in `/workspace`. Close scoring, notification and provider gaps before replacement. |

### Recovery sequence and stop point

1. Preserve the running R7 system and both candidate datasets. Keep the recovered application disconnected from operational storage. Avoid switching the old application to the 110-version schema or starting original workers.
2. Under separate backup and restore approval, use the [operational runbook](../OPERATIONAL_RECOVERY_RUNBOOK.md) with fresh targets. Protect the active database and both earlier candidates, validate key custody and verify independent recoverability. Never overwrite the historical rehearsal or treat same-volume copies as disaster recovery.
3. Reconcile the extra DevForge owner, the active platform identity and administrative evidence. Compare IDs, source URLs, versions, conversation and consent history, alerts, pending work and delivery stops on isolated copies. Rehearse the five missing versions only on a new clone of an approved candidate. Capture before/after fingerprints. Stop on unexplained differences.
4. Reproduce the exact locked environment when authorized. Repeat native Huginn, DFS, geographic and browser tests, resolve the four legacy script failures and single model failure, and verify a controlled job cycle with external delivery disabled. Require operator review of this matrix before any cutover decision.
5. The [complete blocker register](../revenueos/DECISIONS_AND_BLOCKERS.md) and [release gates](../RELEASE_GATES.md) remain in force. R0-SEC-F.2C-R2 remains **BLOCKED**. Security acceptance, publication and deployment remain **on HOLD**. This functional review gives no security acceptance or permission for the next phase.

## Evidence and change inventory

- Retained new network `dfs-recb-private`, volume `dfs-recb-ec4dbfde-data`, databases `dfs1b_checks`, `recb_huginn` and `recb_text`, and four stopped test containers. Docker reported post-stop exit codes 0 for `dfs-recb-pg`, 137 for `dfs-recb-rails` and `dfs-recb-checks`, and 1 for `dfs-recb-loopback`. Results were collected before shutdown. The original three persistent containers remained up.
- Local evidence under `%TEMP%\dfs-rec-b-ec4dbfde` includes synthetic test output, selected filtered summaries, route and notification probes, generated browser assets, screenshots and a junction to the existing Node modules. The temporary folder is machine-local and subject to OS retention. Treat the test environment as private. No raw operational records were copied into it.
- REC-B added this report and appended [project progress](../PROJECT_PROGRESS.md) only. Existing REC-A plan, blueprint and progress entries preserved. No changes to source, migrations, dependencies, tests, operational services or master. No commit, push, deployment or external expenditure.
- Guidance used for REC-B included DFS testing and QA, database governance, architecture and documentation control. See the [R0-D index](../revenueos/README.md) for planning authority. Owner review pending.
