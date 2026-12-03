# Phase 3F — Infrastructure verification and consolidation

Completed verification: 2026-12-03 (Africa/Lagos). Reviewed baseline: `a78686f59cdf052e5d8b0ace11bc420ad911846f`. Branch: `dfs-intelligence-v2`. This report accompanies the Phase 3F commit; use Git history for its immutable commit ID.

## Outcome

Rails/PostgreSQL remains the authoritative foundation. The consolidated isolated regression pass completed, three protected backups restored and migrations preserved existing records. Two confirmed defects were fixed. The system is ready for architectural review and bounded Phase 4 planning around existing backend capabilities, **not production or autonomous communication**. No original/operational database was migrated, original volume changed, UI redesigned, paid model called, live mailbox connected or prospect contacted.

## Boundaries and missing connections

| Boundary | Implemented and verified | Missing or deliberately disabled |
|---|---|---|
| Rails/PostgreSQL | Existing CRM/memberships/authentication; additive infrastructure migrations and constraints | Operational adoption of new migrations requires approval |
| Huginn/discovery | Existing collectors, classifications, scheduling contract and persistent lead deduplication; controlled collector regressions | No live public/Facebook scan performed in this phase |
| Sellbird | Independent business state/identities and network-denied draft stores at upstream `8c743f1c475f61f7b2c04e50501cf6938a126ed6` | No Rails relay bridge, native sender, autopilot, mailbox or AI token |
| IntegrationHub | Signed intake, mappings, capability state, quarantine, durable replay and retries | Processing an event does not automatically run MailboxIngestion; no retry poller |
| Mailbox ingestion | Independent fixture message identity, encrypted evidence, thread history and takeover | Gmail/Graph reader/OAuth and live reconciliation absent |
| AI management | Scoped policies/profiles, reservations, structured validation and mock provider contracts | Existing discovery still uses its own compatible provider path; no automatic profile bridge, Academy or RAG service |
| CommunicationGateway | Exact human approval, transactional outbox, final policy checks, mock receipt and uncertainty | No real transport, outbox dispatcher or live-provider receipt reconciliation |
| Existing CRM | Business/owner/assignee scopes, follow-ups, notes, notifications and outreach safeguards preserved | New infrastructure service administration is not yet exposed through complete UI/API contracts |

Do not introduce another CRM, consent authority or scheduler to fill these gaps. See [frontend inventory](FRONTEND_READINESS.md). The complete sequence is exercised by explicit harness calls at existing service boundaries; there is no claim that a production event automatically traverses every service.

## Confirmed defects and fixes

1. `CustomerSourceAgent#get_json` and internal Telegram `Alerts.telegram` instantiated Net::HTTP directly, bypassing the existing configured outbound proxy helper. Both now call `OutboundProxy.configure_net_http`, retaining HTTPS and their prior connect/read timeouts. A no-socket interceptor failed before the fix and passed after it on both paths. No live Facebook or Telegram request was used. This fixes configured proxy enforcement; it does not make trusted generic Huginn agents a communication-policy sandbox.
2. `CommunicationGateway` final authorization did not check an existing lead's email `draft_only` mode. Added the existing-state veto before mock dispatch. Both-business composed tests prove draft-only/takeover deny delivery, followed by explicit manual approval producing exactly one mock receipt.

The Telegram regression transport mock was updated to intercept constructed clients before any socket opens. Initial composed-test cleanup tried association `delete_all`, which attempted to null a required foreign key; corrected fixture cleanup to an explicit scoped relation. This was a test-harness defect, not a failed customer migration. Only affected final checks were rerun. Test data remains confined to `dfs1b_checks`; it is not an operational CRM.

## Backup and migration rehearsal

Source PostgreSQL was **18.7**, and the isolated target used the same version. Read-only consistent custom-format dumps were created for the V2 browser database, original recovery reference and fully migrated test baseline. Source before/after inventories matched; each restore reproduced all public table counts and sorted row-content fingerprints exactly. Archives and application keys are CurrentUser DPAPI-protected outside Git. No unencrypted dump file was created by the harness.

| Source database | Tables before → after migration on copy | Migration rows before → after | Retained rows |
|---|---|---|---|
| dfs1b_browser | 20 → 38 | 81 → 85 | Unchanged |
| huginn recovery reference | 20 → 38 | 82 → 86 | Unchanged |
| dfs1b_checks | 38 → 38 | 86 → 86 | Unchanged |

The recovery reference and check snapshot each contained 1 user, 23 agents, 7 leads, 1 conversation entry and 1 credential. The browser snapshot contained 1 user, 7 agents and no leads or credentials. Full original table fingerprints, including memberships and existing consent/conversation state, were compared, rather than just these representative counts. Credentials were checked for readability without returning values; synthetic evidence cipher round-trip passed. This does not verify provider permissions or token freshness.

All restored copies passed validated-constraint, ready/valid-index, required uniqueness and global-stop checks. A deliberately failing migration rolled back both its DDL and schema version. The first failure-injection script used an invalid synthetic migration timestamp; corrected it before exercising the actual rollback. Existing recovery/browser migration counts were rechecked as **82/81**, confirming they were not migrated.

Target: `dfs3f-rehearsal-20261202`, separate volume `dfs3f-rehearsal-20261202-data`, internal network, no published port or workers. Backup manifest: `%LOCALAPPDATA%/DFS-Recovery/phase3f-20261202-135621-manifest.json`.

| Archive | Plain archive SHA-256 | Protected archive SHA-256 |
|---|---|---|
| dfs1b_browser | `58194dd6672f0b2c22d75e86e7c794f5581e2a01873cb1a4f1c5bfbd608f0b09` | `d19d51c6c9d04768e7d9f3effdcbebeab78d8db8f74f62ccda4314e084f8f67f` |
| huginn | `18526eba7a4823fb67e771deed1587265841b93a5f2a715194c8cf5b2f75c1d7` | `5668338dffd913bfd78f023fc0f178b1ff7d30aaba90b20aa33b64f5b54149f8` |
| dfs1b_checks | `128c4e17cf01bb526c0d84e6bc4f31915b6241409c2855de288f8d14033602ab` | `57512430c1c1b89b59462a1e68a3a2a5b085def898451e621e29b214013d5d9c` |

No key values, key fingerprints, credential values or customer contents are included here. Same-user DPAPI readback was verified; portable disaster recovery/offsite key escrow is still a gate. See [recovery runbook](OPERATIONAL_RECOVERY_RUNBOOK.md).

## Consolidated regression evidence

One consolidated pass, with only the failing final composed test and remaining proxy test resumed after fixture cleanup correction. **19 process invocations, 235 PASS assertion groups, all final exit codes zero**. These are runner assertion groups, not 235 independent RSpec examples. Sources, AI and notification transports were controlled/mocked; no external delivery was attempted.

| Check | PASS groups | Seconds |
|---|---:|---:|
| customer_source | 1 | 28.16 |
| customer_intent | 55 | 17.89 |
| lead_discovery | 10 | 32.02 |
| feed_scanner | 68 | 30.73 |
| lead_alert | 4 | 9.04 |
| follow_up | 2 | 10.85 |
| property_operations | 1 | 11.11 |
| outreach | 4 | 24.68 |
| ollama_lead | 2 | 13.24 |
| live_operations | 3 | 17.27 |
| hub-ingest | 12 | 17.39 |
| hub-recover | 4 | 15.45 |
| mailbox-seed | 9 | 18.01 |
| mailbox-recover | 2 | 14.49 |
| ai | 8 | 17.17 |
| communication | 30 | 23.77 |
| communication-recover | 3 | 11.65 |
| composed-flow | 15 | 26.58 |
| proxy | 2 | 13.25 |

Coverage includes source and feed failures, buyer intent, zero-result success, normalization, CRM persistence, deduplication, reminders, notification uncertainty, approval, consent revocation, opt-out, cross-business denial, signed/altered webhook replay, concurrent duplicate handling, independent mailbox identity, AI model/task/budget denial, outbox claims and second-process recovery. The composed test exercises both DFS DevForge and Alexis Prime Properties: discovery → simulated Ollama → lead → signed notification plus independent fixture mailbox evidence → mock AI draft → explicit human approval → mock delivery → uncertainty reconciliation → audit. It asserts no queued automatic outbound jobs.

Earlier Phase 1B/2 targeted Rails evidence (294 examples) and Phase 3B isolation/send-denial acceptance are reused, not represented as rerun. No full upstream suite or visual browser redesign suite was run. Phase 3F HTTP integration checks exercise actual Rails sign-in, home, CRM and Agents rendering; UI assets remained unchanged.

## Performance and controlled interruption

Five serial samples per route/condition, not load testing. Baseline localhost first sign-in GET was 8.14 seconds (cold/warm effects are not separated). All GETs returned 200, all synthetic sign-ins redirected successfully and authenticated pages returned 200. Synthetic authenticated records were rolled back.

| Condition | Localhost sign-in GET min / median / max ms | In-process sign-in POST min / median / max ms |
|---|---|---|
| baseline | 85.58 / 286.84 / 8140.83 | 134.27 / 187.95 / 338.97 |
| two_isolated_sellbird_services | 35.51 / 53.06 / 78.13 | 127.86 / 160.09 / 428.39 |

With both isolated services running, authenticated home/CRM/Agents requests were all below 723 ms in this small sample. The two Sellbird services used about 26.8 and 41.2 MiB (192 MiB limits); Rails browser used 324.4 MiB. Docker reported 3.749 GiB available. These are snapshots, not peak measurements. Baseline sampling briefly overlapped the tail of regression processing; it is not a controlled benchmark proving a speed improvement.

One disposable DevForge service was SIGKILLed; Rails stayed available and both services became healthy after restart. Their network mode was `none`, with no published ports. Earlier Phase 3B evidence covers workspace-state preservation and containment after restart. Disposable performance containers/volumes were cleaned up only within their random project. The historic >30-second sign-in failure was not reproduced; no definitive root cause is claimed. Resource contention/cold startup remain hypotheses. No authentication timeout configuration was weakened.

## Security findings and limitations

- Inventoried **80 agent source files** in [HUGINN_CAPABILITY_INVENTORY.md](HUGINN_CAPABILITY_INVENTORY.md). HTTP/webhook, SMTP/social, IMAP/storage, scripts/processes and scheduler/control capabilities need separate AI exposure controls. Future AI allowlist remains empty. The upstream trusted-owner model intentionally permits many integrations; this is not by itself an unauthorized-user vulnerability.
- Focused Codex Security Standard scan `d973d21d-7822-4253-9db3-921570ba8cde` completed against the baseline snapshot with one medium proxy-policy finding. The current source patch and no-socket regression address it. Parent-only review, no independent penetration test; the scan records the pre-fix snapshot.
- Custom high-confidence pattern triage covered 1,034 tracked files. Four private-key marker hits were documentation placeholders in the Google Calendar agent and vendored dotenv README, not real key material. Gitleaks and OSV-Scanner were unavailable. This is **not** a comprehensive secret/history or dependency scan.
- Saved Docker Scout 1.28.0 report for Sellbird image `sha256:4acd1c04155f20cd15d33e07d20287c3a8ce225ce286536ba570b39efdc06fd9`: 162 packages, seven vulnerable package groups, **19 high / zero critical** in the requested high/critical-only filter. Groups: krb5, openssl, util-linux, sqlite3, zlib, pam, glibc. This is advisory matching, not proof of reachable exploitation. Medium/low advisories were not evaluated by this filtered result.
- The subsequent Rails image scan was blocked by Docker Scout sign-in. PostgreSQL image and full application lockfile advisory verification remain incomplete. No credentials were requested, scanner entitlement bypassed, system tool installed or image upgraded automatically.
- Proxy controls apply to configured HTTP clients; arbitrary third-party and non-HTTP protocols still require separate containment. Internal alerts are not prospect communications. Model output and email content cannot confer gateway authority.
- Retention scheduling, disk quotas, offsite key recovery, stale AI reservation release and operational alerting remain documented gates. Uncertain gateway claims must never be retried automatically.

## Files and next review

Application fixes: `app/models/agents/customer_source_agent.rb`, `app/services/lead_intelligence/alerts.rb`, `app/services/lead_intelligence/communication_gateway.rb`. Updated notification regression: `spec/lead_alert_docker_check.rb`.

New verification runners: `spec/phase3f_flow_check.rb`, `spec/phase3f_latency_check.rb`, `spec/phase3f_migration_check.rb`, `spec/phase3f_proxy_check.rb`. New local tools: `ops/phase3f_recovery.py`, `ops/phase3f_migrate.py`, `ops/phase3f_regression.py`, `ops/phase3f_performance.py`, `ops/phase3f_inventory.py`. `.gitignore` excludes Python bytecode. Evidence logs/backups are excluded from Git.

Documentation: this report, FRONTEND_READINESS, OPERATIONAL_RECOVERY_RUNBOOK, RELEASE_GATES, HUGINN_CAPABILITY_INVENTORY, and updates to PROJECT_PROGRESS, SYSTEM_ARCHITECTURE and SECURITY_POLICY. Existing schemas, routes, frontend, original preferred assets and design references were not changed.

Recommend architectural acceptance of the consolidation and bounded Phase 4 planning, with [release gates](RELEASE_GATES.md) explicitly retained. Do not present mock-only bridges as live integrations or authorize production from this evidence.
