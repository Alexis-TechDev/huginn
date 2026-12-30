# Progress

## DFS RevenueOS · R0-D reconciled documentation inventory (awaiting owner review)

Reconciled all 14 documents in the [RevenueOS product documentation inventory](revenueos/README.md) against the Consolidated Master Blueprint v1.0 (21 December 2026 Reconciliation Supplement and 15 December 2026 Approved Strategic Blueprint Appendix), committed [R0-A](reports/REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) / [R0-B](reports/REVENUEOS_R0B_GEOGRAPHIC_ADMISSION_GUARD_REPORT.md) records, and historical V2 specifications at local `HEAD 1815785614230f29563a14bae35a8ac5877937b4` on `dfs-intelligence-v2`. Applied owner-approved working resolutions `C1`–`C10`, including six reconciled divisions under `C2` (`#12`/`#13` → Stage 5, `#21` → Stage 10, `#6`/`#19`/`#41` → cross-stage), Paystack and Flutterwave as candidates (`C5`), nine additional Appendix §21 integration capability categories (`C7`), canonical `A0`–`A5`/`F0`–`F5` working definitions (`C4`), the preserved 95-point lead-scoring rubric (`C10`), formal eight-step R0-E skills and plugin evaluation governance (`C9`), public platform scope deferred to separately authorized `R0-F`, proposed `R0-H` consolidation preconditions, and non-destructive cross-references in [AGENTS.md](../AGENTS.md), [CLAUDE.md](../CLAUDE.md) and [docs/MASTER_BLUEPRINT.md](MASTER_BLUEPRINT.md) (`C6`).

All requirements are explicitly labelled `Approved`, `Proposed`, `Unverified`, `Unresolved` or `Superseded`; remaining unresolved decisions and unverified assumptions are recorded in [outstanding decisions and release blockers](revenueos/DECISIONS_AND_BLOCKERS.md). `R0-SEC-F.2C-R2` remains **BLOCKED**. Security acceptance, publication, deployment, `R0-E`, `R0-F`, commit and push remain **ON HOLD**. Zero skills/plugins were installed or connected, and the separate scratch prototype remains untouched. Verification for this checkpoint is strictly limited to documentation consistency and read-only Git status checks; no application, test, dependency or security checks ran. Final R0-D acceptance awaits explicit owner review.

## DFS RevenueOS · R0-SEC-F.2C-A Action Text Trix · 21 December 2026

Git provenance record only: commit `1815785614230f29563a14bae35a8ac5877937b4` (`HEAD` on `dfs-intelligence-v2`, 13 commits ahead of local `origin/dfs-intelligence-v2`) updated `action_text-trix` to `2.1.20` in `Gemfile.lock` (1-line change). OmniAuth `2.4.1` (`GHSA-hrv3-7rwv-g99h`) and JWT `3.3.0` (`GHSA-gp6v-qjfx-hrxc`) remain locked under blocked `R0-SEC-F.2C-R2`. Private continuity context is tracked in [release blockers](revenueos/DECISIONS_AND_BLOCKERS.md) without reproducing private evidence. No new verification or security checks were executed during R0-D.

## DFS RevenueOS · R0-SEC-F.2B Crass · 21 December 2026

Crass moved from 1.0.8 to 1.0.10 through a one-line lockfile correction. The frozen x86_64 Linux bundle preserved all seven lockfile platform declarations and every other version. On the verified December 21 Trivy database, six package/advisory pairs fell to four. GHSA-cpc4-vxpc-8mf7 and GHSA-r354-rvfx-wqvc cleared, and no pair was added. The open dependency findings are the two Action Text Trix advisories, JWT and OmniAuth. Prioritize the High Trix advisory in the next separately approved review.

The synthetic scenario display and import preview, sanitizer, authentication, tenant isolation, geographic admission and discovery, source attribution, and mock communication checks passed. The existing scoped RSpec suite passed 31 examples. Lint, type checking, both builds, 19 mocked browser cases and seven Rails-backed public-error cases passed. The detailed-error diagnostic textarea and previous mocked-browser failure still qualify the browser evidence.

Conditional pass for local Linux development pending independent review. Security acceptance, publication and deployment remain on hold. Six platforms remain unverified. Fifteen Brakeman warnings, 15 Semgrep findings, four unresolved credential candidates and four infrastructure warnings remain open, along with shared-cache and multi-process throttling, release-target and deployed-image validation, the R0-B independent holdout and the R0-C gateway lock-order correction. Private checkpoint evidence is retained outside Git.

## DFS RevenueOS · R0-SEC-F.2 · 21 December 2026

Addressable 2.10.0 (67e2b6ed) and Puma 8.0.4 (9c929686) cleared 14 Addressable and two Puma advisory matches in the local scans. The refreshed Trivy baseline also flagged two Crass 1.0.8 advisories that remain open. Both candidate locks preserved all four F.1 fixes and seven platform declarations. Only x86_64-linux ran with Ruby 4.0.10, Bundler 4.1.0 and Rails 8.1.4.1.

Both candidates passed the isolated application and mock recovery checks and all seven Rails-backed browser cases with public errors. The combined detailed-error run passed six of seven. Separate Back-navigation observations on the starting lock and both candidates returned 404 with one hidden Rails diagnostic textarea. The combined public-error observation returned 404 with zero selector matches. The original assertion remains in place. Lint, type checking and both builds passed. Mocked Playwright passed 19 of 19 on repeat after one initial legacy-case failure.

Local conditional pass pending independent review. Verify shared-cache throttling across processes and test the intended release platform. Security acceptance, publication and deployment remain on hold. Source, credential and infrastructure warnings, the R0-B holdout and the R0-C gateway lock-order issue remain open.

## DFS RevenueOS · R0-SEC-F.1 · 18 December 2026

Rack 3.2.9, rack-protection 4.2.2, websocket-driver 0.9.2 and websocket-extensions 0.2.0 cleared the 14 targeted package/advisory matches in the local scans. All seven locked platforms were preserved. The Rack-only and combined bundles passed the isolated PostgreSQL regressions on Ruby 4.0.10 and Bundler 4.1.0, including mock-only gateway recovery. Lint, type checking, builds and 19 mocked browser cases passed. All seven Rails browser tests passed on both candidates with public error rendering. The detailed-error browser run counted one extra element after Back. Separate request checks found a hidden Rails diagnostic textarea, but the original failed browser DOM was not retained. The original lock and both candidates returned the same 404 without the CRM board or inspector. The throttle test required an active Rails cache. No application or test code changed. Keep security acceptance and publication on hold pending independent review. Addressable, Puma, earlier source and credential warnings and the separate R0-C gateway lock-order issue remain open.

## DFS RevenueOS · R0-A and R0-B · 17 December 2026

[Engineering baseline](reports/REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) recorded at `8d0d5e830713fc1eaa23a1174822c120070a6c02`. [Geographic admission guard](reports/REVENUEOS_R0B_GEOGRAPHIC_ADMISSION_GUARD_REPORT.md) implementation at `20975d8a276bfe14a914250d38bc78af5ccd31cc`. Local checkpoints only. All six reported false admissions reproduced on 4B.3B.2 and denied on the candidate. The 42 synthetic intake cases, five boundary checks, earlier 25-case evaluator and focused regressions passed. The separate independent holdout was unavailable. Independent review and owner authorization remain required. The gateway claim/revision lock issue stays open for R0-C. No later stage started.

## Phase 4B.3B.2 semantic geographic qualification

The corrective candidate introduces structured geographic claims, dimension-aware destination checks and cumulative attributed reviewer interpretations. Re-assessment preserves source observation time, and legacy overrides surface as review-required. Independent review remains the gate for publication and Phase 4B.3C. See the [semantic security report](PHASE_4B3B2_SEMANTIC_GEOGRAPHIC_SECURITY_REPORT.md).


## Phase 4B.3B.1 · Geographic qualification corrections

The corrective checkpoint evaluates exclusions across applicable source dimensions, separates remote delivery countries from local markets, and records reviewer interpretations independently of source claims. See the [follow-up report](PHASE_4B3B1_GEOGRAPHIC_SECURITY_REPORT.md) for verification and review scope.

## Phase 4B.3B · Geographic discovery enforcement

The local candidate connects company geography to discovery, intake, enrichment and re-analysis. The [Phase 4B.3B report](PHASE_4B3B_GEOGRAPHIC_DISCOVERY_REPORT.md) records the disposable verification status and rollout requirements. Discovery history and command centre work remain deferred.

## Phase 4B.3A · Geographic Intelligence foundation

Company onboarding and the V2 workspace expose a versioned, company-scoped targeting policy. Administrators can search the offline place catalogue, review nearby recommendations, configure inclusions and exclusions, and preview a temporary device-based radius without transmitting device coordinates. The [geographic architecture](GEOGRAPHIC_INTELLIGENCE.md) documents the policy, additive migration and provider boundary. Geographic discovery and qualification remain in Phase 4B.3B.

## Phase 4B.2.4.2 · Communication lock order

Telegram dispatch and administrative sends use the same global stop and policy ordering as gateway dispatch. Two separate PostgreSQL connections verified contention on the stop row and cancellation during an in-flight gateway operation. See the [security report](PHASE_4B24_SECURITY_REPORT.md#phase-4b242--communication-lock-order) for evidence and the remaining independent review gate.

## Phase 4B.2.4 · Security corrections and commercial architecture

The checkpoint addresses the five independent Phase 4B findings. The [security report](PHASE_4B24_SECURITY_REPORT.md) records the migrations, compatibility effects, test evidence and independent review gate. The [roadmap](DEVELOPMENT_ROADMAP.md) sequences geographic, central AI, subscription, payment and later private company capabilities.

## Phase 3E · Communication and delivery controls

2026-12-02: Implemented a mock-only prospect communication gateway, business policies, exact-envelope/revision approval, encrypted durable intents, transactional outbox, emergency stops, final authorization checks, cancellation, receipts and non-retrying uncertain-delivery reconciliation. Existing CRM approval/job paths now use or fail closed at the gateway. Generic email agents are restricted to owner notifications; internal CRM notifications remain intact. Final focused checks passed 30 groups plus 3 second-process recovery/cleanup groups. Relevant outreach, follow-up, read-only mailbox and AI management regressions passed using isolated fixtures and mocks. No operational migration, live sending, paid model, redesign, deployment or Phase 3F work occurred. [Report, file inventory and remaining gates](PHASE_3E_COMMUNICATION_CONTROLS_REPORT.md).

## Phase 3D · AI provider management

2026-12-02: Added business-scoped model profiles, provider/model/task permissions, durable replay-safe request reservations, monthly request/budget controls, encrypted results and provider audits. Ollama reuses the existing local agent; OpenAI and Anthropic remain mock-only and cannot make paid requests. Existing discovery behavior remains unchanged. Eight focused assertion groups and the relevant Ollama, live-operations and outreach regressions passed in isolated Docker with synthetic inputs and intercepted transports. No operational database migration, live API, UI change or Phase 3E work occurred. Review [implementation evidence and limitations](PHASE_3D_AI_PROVIDER_REPORT.md) before adoption.

## Phase 3C · Read-only email ingestion

Implemented fixture-only provider-neutral reads, persistent mailbox and thread identity, encrypted message evidence, safe conversation insertion, quarantine and controlled reconciliation. Restart and concurrent-retry tests produced one conversation entry and zero outbound jobs. Relevant outreach, follow-up and Phase 2 regressions used simulated transports. Live providers, mailbox polling and retention scheduling remain integration work. [Phase 3C report](PHASE_3C_EMAIL_INGESTION_REPORT.md).
2026-11-30: dedicated dfs-intelligence-v2 branch created from master; user confirmed Codex clone and clean tracking branch. Initial requirements and static design references added in this documentation commit. No application implementation, integration verification or tests yet. Remote root appears to be Rails/Huginn; original local DFS customizations not yet compared. Next: read-only audit, compare local checkpoint and remote, preserve data/configuration, propose migration plan. Do not start live outreach. Update this file after each phase with commits, tests, decisions and blockers.

## 2026-11-30 · Phase 1 existing system audit

**Status:** Source and checkpoint comparison complete. Recovery and runtime parity require an isolated environment and owner review. [Read the audit, migration gates and file inventory](PHASE_1_EXISTING_SYSTEM_AUDIT.md).

- Fast-forwarded the V2 checkout from `c1850b84` to `ac1bd346`. Read the two agent instructions, 13 specification files and four design files.
- Found 89 original-only files, 11 shared files with content differences and 19 V2-only files. The bare UI checkpoint at `17233d2` contains 34 files. Preserve the Rails CRM, seven migrations, scheduler, original assets, credential references, consent controls and delivery history before integrating new services.
- The existing PostgreSQL volume was present. All three original containers were stopped. Current data counts, working credentials and a restorable backup remain unverified. No original service was started.
- Offline Ruby syntax baseline passed on 541 original and 489 V2 files. Full Rails, Docker integration and browser suites were not run against a database during this audit. Historical integration results and their limitations are recorded in the report.
- Inspected development connector capabilities and named plugin permission settings. Production grants, costs and entitlements require provider-specific review.
- Next decision: approve an isolated recovery/parity rehearsal and Phase 2 Sellbird evaluation. Keep the original installation authoritative. No implementation or deployment started.

## 2026-12-01 · Phase 1B recovery review

Recovered the original Rails/Huginn customizations onto the V2 branch. An encrypted PostgreSQL 18.7 dump restored independently. All 20 public tables matched the snapshot and all 82 migrations were present. The original stack remained stopped. Read the [recovery report](PHASE_1B_RECOVERY_REPORT.md) for checksums, operator steps, file classifications, commit references and outstanding release gates.

All ten isolated Docker checks passed using controlled transports. Targeted Rails specs passed 294 examples. A synthetic account passed browser sign-in, workspace switch and navigation checks. The authority remains Rails and PostgreSQL with Huginn and local Ollama. Sellbird evaluation, paid providers, deployment and frontend redesign await separate review.

## 2026-12-01 · Phase 2 Sellbird evaluation

Evaluated upstream Sellbird v0.5.0 at `8c743f1c475f61f7b2c04e50501cf6938a126ed6` against the reviewed DFS baseline `77e303f9`. The draft-only adapter runs in the test harness. Rails owns conversation history, approval, suppression and takeover. Huginn remains responsible for discovery and schedules.

The stdio server advertised 56 tools. Its two selected upstream suites passed 55 tests. The Rails adapter passed 18 checks on synthetic records. The ten existing Docker regressions and 294 targeted Rails examples also passed. No live mailbox, model or delivery provider was connected for the evaluation.

Architectural review should decide whether to build durable tenant mappings, a read-only mailbox reconciler and a credential-isolated per-business draft service. Native Sellbird sending can operate independently of Rails. Approve a deployment and licensing design before granting access to customer data. [Phase 2 evaluation, test evidence and release gates](PHASE_2_SELLBIRD_EVALUATION.md).

## Phase 3A · Central integration infrastructure

Implemented business-scoped connections and capability health, durable lead mappings, signed HTTP intake, encrypted event evidence, deduplication, quarantine, retry scheduling metadata, reconciliation and actor-attributed audits. Authorization uses existing business memberships and Huginn credential references. Connections begin disabled.

Sixteen targeted assertions passed, including simultaneous duplicates and recovery in a second process. All ten existing DFS Docker regression scripts passed with isolated transports. The final migration was exercised on disposable databases only. Production onboarding, automatic retry dispatch and mailbox integration await separate review. [Phase 3A implementation and verification report](PHASE_3A_INFRASTRUCTURE_REPORT.md).

## Phase 3B · Sellbird service isolation

Prepared a standalone Linux amd64 Sellbird v0.5.0 draft-storage profile at upstream revision `8c743f1c475f61f7b2c04e50501cf6938a126ed6`. Two uncached builds matched. Both synthetic business workspaces passed startup, credential isolation, pending-only proposal, send denial, network containment, restart and shutdown checks. The supporting Rails suites passed 18 Phase 2 checks and 16 Phase 3A checks. The test containers and synthetic volumes were removed.

Rails retains authority for customer records and communication decisions. The standalone profile has no connection to Rails, provider mailboxes or external networks. Distribution obligations, operational key custody and customer-data readiness require separate review. [Phase 3B report and build instructions](PHASE_3B_SELLBIRD_ISOLATION_REPORT.md).

## Phase 3F · Infrastructure verification and consolidation

2026-12-03: Protected three PostgreSQL 18.7 snapshots, restored to a separate volume and rehearsed pending migrations with retained-row fingerprints, constraints/index checks and injected migration rollback. Original recovery/browser migration counts remain 82/81. Consolidated 19 isolated processes passed 235 assertion groups, including both-business synthetic service composition and second-process recovery. Fixed custom HTTP proxy enforcement and the gateway draft-only veto. Two isolated Sellbird services passed responsiveness/interruption checks alongside Rails; historical sign-in timeout was not reproduced. No UI or operational migration occurred. Security gates remain: 19 high Sellbird image advisories, comprehensive secret/dependency scanning incomplete, portable key recovery and missing live bridges. [Full evidence](PHASE_3F_INFRASTRUCTURE_VERIFICATION_REPORT.md), [frontend readiness](FRONTEND_READINESS.md), [recovery](OPERATIONAL_RECOVERY_RUNBOOK.md), [release gates](RELEASE_GATES.md). Ready for bounded Phase 4 planning review, not production/autonomous operation.

## Phase 4A · Frontend architecture and design foundation

Added the opt-in `/workspace` React/TypeScript/Tailwind shell with responsive navigation, account controls, server-authorized workspace switching and a real CRM overview. The original CRM stays available at root. The single JSON contract shares existing lead visibility rules. See [Phase 4A report](PHASE_4A_FRONTEND_FOUNDATION_REPORT.md) and [frontend architecture](FRONTEND_ARCHITECTURE.md) for test evidence and the Phase 4B boundary.

## Phase 4B.1 · Foundation corrections

The workspace validates responses before rendering and confirms business scope before enabling CRM links. It supports browser history and bounded request recovery, enforces a workspace CSP, and shows denser mobile lead rows. See the [foundation corrections report](PHASE_4B1_FOUNDATION_CORRECTIONS_REPORT.md) for test and screenshot evidence. Phase 4B.2 awaits architectural approval.

## Phase 4B.2 · CRM and sales pipeline

Added server-paginated lead management, the existing-stage pipeline and lead profiles in the Rails-hosted workspace. Supports attributed internal notes, timezone-aware follow-ups and version-checked stage updates. The isolated Rails and browser tests passed, including competing writes and isolation. See the [Phase 4B.2 report](PHASE_4B2_CRM_PIPELINE_REPORT.md). Phase 4B.3 awaits architectural approval.

## Phase 4B.2.1 · CRM integrity and security hardening

Legacy and V2 CRM writes check the same version under the current business, membership and lead locks. Authorization failures purge protected frontend data. The phase also preserves independent drafts, validates follow-up instants, counts pipeline records by lane eligibility and displays source and AI-inferred locations separately. See the [integrity report](PHASE_4B21_CRM_INTEGRITY_REPORT.md) for verification evidence and remaining production gates. Phase 4B.3 awaits focused independent approval.

## Phase 4B.2.2 · Legacy security and consistency

Legacy stage denial now clears the protected document, conversation mutations check current authorization under the CRM locks, and filtered lane totals use the same authorized scope as the cards. Re-analyze verifies ownership and version before and after provider computation. On 2026-12-12 local verification passed Gates A and B with 113 PostgreSQL assertions and 19 Chrome tests, including real Rails-to-Chrome two-editor revocation. Phase 4B.3 awaits focused independent Astra review. [Legacy security report](PHASE_4B22_LEGACY_SECURITY_REPORT.md)

## Local company access administration

System admins can grant an existing user a member, admin or owner role in one active company at a time from Company access. Existing memberships retain their current roles. The local Rails and PostgreSQL request check in spec/company_access_docker_check.rb passed for separate company grants, invalid roles, duplicate submissions and denial of read and write access to a company admin. The localhost browser redirected a signed-out visitor to sign-in.

## Client company search profiles

System admins can add a client company in /admin/companies, describe its services or features, and edit the terms used to match buyer requests. Saving a company creates an owner membership for the administrator. Sources and additional user memberships are configured separately. New clients use explicitly company-scoped discovery and per-company duplicate detection. The two original companies keep their existing classification rules.

The isolated Rails and PostgreSQL checks in spec/company_profiles_docker_check.rb and spec/company_access_docker_check.rb passed. Verification covered profile creation and edits, role restrictions, RSS source registration, a synthetic feed scan, seller rejection, shared source URLs across clients, and duplicate suppression within a company. The preview migration completed and the live localhost form route redirected signed-out requests to sign-in.

## Phase 4B.2.3 · Multi-company consolidation

The workspace now runs locally on persistent PostgreSQL storage. Reconciled memberships and restored records survived a PostgreSQL restart. An isolated restore of the encrypted pre-transition backup succeeded. Phase 4B.3 awaits independent review of both checkpoints. See the [multi-company consolidation report](PHASE_4B23_MULTI_COMPANY_CONSOLIDATION_REPORT.md) for verification and recovery outcomes.

## DFS RevenueOS · R0-REC-A preservation and source recovery

Preserved local master at `2efb36f190960dc939fa3b4711fecc9b928d5aac` with a local-only recovery ref and a complete-history Git bundle verified against the captured master and origin/master refs. The sibling recovery worktree uses `codex/dfs-intelligence-v2-r0-rec-a` at `ec4dbfde53aca9ad780b61167f35757ec252a221` for the R0-D documents and the application baseline at `18157856`. Both branches retain all 13 original checkpoint commits.

Compared the original tracked paths, restored route and all 51 deleted template contents against Git history. The recovered set contains 38 original Huginn views and 13 DFS views. The [recovery plan](reports/REVENUEOS_R0_REC_A_RECOVERY_PLAN.md) records backup custody, the local blueprint and the proposed review sequence. Runtime, database, deployment and integration state remain unverified. R0-SEC-F.2C-R2 remains BLOCKED. Security acceptance, publication and deployment remain on HOLD. Await owner review before REC-B.

The source and copied blueprint matched by SHA-256. The backup digest matched the recovery plan, and all 13 new local document links resolved.

## DFS RevenueOS · R0-REC-B functional verification

The [REC-B verification report](reports/REVENUEOS_R0_REC_B_VERIFICATION.md) records the read-only Docker and PostgreSQL inventory and isolated synthetic results on recovery HEAD `ec4dbfde`. The active R7 image lacks the 51 recovered templates. Its database has zero pilot businesses or leads. Pre-R7 and rollback copies each retain two businesses and seven leads, with different DevForge owner counts. No operational data was changed.

All 19 mocked and seven Rails browser cases passed within the recorded scope. All 55 authenticated probes returned HTTP 200 with local Graphviz. Selected Huginn RSpec finished at 269/270. Four legacy DFS checks failed. The installed test bundle differs from the lock in eight gems. Synthetic containers were stopped and retained. Exact-lock verification, protected restore rehearsal, identity reconciliation and owner review remain open. Operational recovery and R0-SEC-F.2C-R2 remain BLOCKED. Security acceptance, publication and deployment remain on HOLD.

## DFS RevenueOS · R0-REC-C isolated data recovery

The [REC-C verification report](reports/REVENUEOS_R0_REC_C_ISOLATED_RECOVERY.md) records three Windows DPAPI-protected database backups, matching restores across 167 public table instances and a separate pre-R7 working clone. Both businesses, seven leads, the original administrator and the DevForge-only owner were preserved with their existing scopes. Five recovered-branch migrations added eight empty tables. All 36 original application table fingerprints matched.

All 61 read-only Rails checks passed before and after restarting the isolated working PostgreSQL container. Password login, production keys and exact-lock runtime remain unverified. The new containers are stopped and retained. All three source inventories matched at the final check. No live data or master changes. Operational cutover and R0-SEC-F.2C-R2 remain BLOCKED. Security acceptance, publication and deployment remain on HOLD.
