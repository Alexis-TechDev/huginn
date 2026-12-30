# DFS RevenueOS recovery plan · R0-REC-A

**Working record for owner review.** The recovery branch is the place to resume R0-D review. All later recovery steps below are proposals. This checkpoint covers Git preservation, recovery of original files and planning. Security acceptance, publication and deployment remain on HOLD.

## Which copy to use

| Copy | Purpose | Evidence |
| --- | --- | --- |
| Original checkout, local `master` | Preserve all of the other AI’s work for comparison and selective reuse | `2efb36f190960dc939fa3b4711fecc9b928d5aac`, 19 commits beyond the original checkpoint, including two beyond the recorded remote tip |
| Local-only preservation ref | Stable reference even if master advances | `refs/recovery/local-only/r0-rec-a-master-2efb36f1` points to the same commit |
| GitHub tracking ref at capture | Distinguish changes that had reached GitHub | `5629ebeb6738acc185e68b705e1c679a2609ffc3` |
| Sibling working folder `dfs-intelligence-v2-r0-rec-a` | Review restored DFS/Huginn and reconciled documents on branch `codex/dfs-intelligence-v2-r0-rec-a` | `ec4dbfde53aca9ad780b61167f35757ec252a221` contains the 14 R0-D documents and four later design records. Treat those records as proposals. |
| Original engineering checkpoint | Reference for application, routes, configuration, tests, dependencies and historical records | `1815785614230f29563a14bae35a8ac5877937b4` plus its original 13-commit history relative to `c69b671b` |
| Pre-deletion source | Secondary comparison for the removed templates | `1e28454958ab549d84af4cce12fe934b3921d559` still contains all 51 files. Its pricing form needs review. |

The separate worktree shares the Git object database. The offline bundle provides a second local copy of master and the captured remote-tracking history under `%LOCALAPPDATA%/DFS-Recovery/R0-REC-A-2efb36f1/huginn-master-2efb36f1.bundle`. Git reported complete history for both refs. Its SHA-256 is `93a34b499f93df62b77c9500fbc04d486310c2dc6aadb4ee5612d115d5dae8e7`. The earlier private recovery reference remains in local Git. The bundle covers the two named refs and their reachable history. Local environment files, ignored assets, runtime data, database volumes, credentials and uncommitted recovery documents require separate custody.

The [private consolidated blueprint](../revenueos/DFS_RevenueOS_Consolidated_Master_Blueprint_v1.0.md) preserves the 15 December approved plan and 21 December supplement. SHA-256 of the original Markdown is `eaa106536904f924cfde9e95a77081cc084f704bf69cc17b4ec56ce28a88df0e`. Keep it local. The supplement governs conflicts. Use the [R0-D index](../revenueos/README.md) for topic ownership, the [V2 blueprint](../MASTER_BLUEPRINT.md) for engineering provenance and the [decision register](../revenueos/DECISIONS_AND_BLOCKERS.md) for open approvals.

## What was recovered

The recovery branch contains every tracked path from the original checkpoint. Relative to that checkpoint, its base commit changes four documentation or instruction files and adds 28 documentation and skill files. All application, migration, test and configuration paths match the original baseline. The 51 deleted files match the original Git blobs after checkout line-ending normalization. Of these, 38 match the upstream Huginn base `c1850b84` and 13 are DFS-specific templates. The original routes and Command Centre layout are present together. The source check covers file contents and links. Runtime behavior and stored data remain unverified.

| Restored area | Files | Required parity checks before replacing it |
| --- | ---: | --- |
| Agents | 20 | List, search, edit, inspect, configure and dry-run controlled fixtures |
| Scenarios | 8 | Edit, diagram, import preview, share controls and activation review |
| DFS Lead Intelligence | 12 | Discovery, sources, approval, consent, takeover, follow-ups, geographic correction, export and operations |
| Credentials | 4 | Authorized management, masked display and denial for other operators |
| Events | 2 | Browse and inspect attributed agent events |
| Diagram, jobs, logs, services and Command Centre layout | 5 | Authorized operational navigation, queue and service visibility, recovery links |

## Recovery sequence and decision gates

### R0-REC-B · Prove the restored baseline and protect operational data

1. Record branch, commit, active application location and database identity through a separately authorized inventory. Keep the previous installation, existing customer data and current master available for comparison. A checkout alone does not select which application is running.
2. Determine whether any of the 18 later migrations or account backfills were applied. If present, keep that database with the matching newer application. Avoid connecting the older code to that database until compatibility has been established.
3. Follow the [recovery runbook](../OPERATIONAL_RECOVERY_RUNBOOK.md) under separate approval for protected backup, portable key custody and restore to a disposable target. Compare migration versions, table counts, row fingerprints, ownership, source URLs, lead versions, conversation history, consent and delivery state. Any discrepancy blocks migration.
4. On approved isolated fixtures, verify both pilot workspaces, original login and CRM, V2 workspace, operational routes, alerts and deep links. Retain the existing browser checks for geographic review, approvals, navigation and access revocation. Compare desktop, tablet, mobile and keyboard journeys. Capture test commands, results and outstanding failures.
5. Prepare a parity matrix for every restored action with the proposed replacement, responsible role, URL, evidence and fallback. Keep owner-only Huginn controls separate from ordinary customer tools. Maintain mock-only communication and disabled external effects.

**Exit evidence** includes a verified isolated restore, reviewed compatibility report, reproducible baseline results and an accepted parity matrix. On a failure, retain the disposable evidence and continue using the preserved source references for diagnosis. No operational cutover follows automatically.

### R0-REC-C · Unify accounts, leads, discovery and communications

- Review `69d20248` for the account and membership model. Prepare an explicit owner and membership mapping per business. Avoid automatically grouping unrelated businesses or promoting workspace roles into account roles. Keep existing IDs, source links and permissions. Verify the no-workspace, multiple-account, revoked and suspended cases across the original and RevenueOS workflows.
- Connect Radar, inbound submissions, opportunities, deals, appointments and proposals to one authoritative customer history. Keep external source identity, exact source URL where applicable, first observation, original evidence, deduplication keys, campaign attribution and reviewer decisions. Resolve duplicates and conflicts through review before any import.
- Compare `744ac59f` with [the growth specification](../revenueos/BUSINESS_GROWTH.md). Keep the working 95-point rubric at intent 25, budget 20, geography 15, timeline 10, compatibility 10, engagement 10 and readiness 5. Record any proposed change separately. Keep geographic admission, commercial intent and consent as independent controls.
- Preserve Nigeria-first DFS DevForge targeting and Rivers State, especially Port Harcourt, land-buyer targeting for Alexis Prime Properties. Require the outstanding independent R0-B holdout. Evaluate the R0-C change at `6b36d001` separately under the applicable authorization. Carry forward exact draft approval, human takeover, suppression, stops and reconciliation of uncertain outcomes.

**Exit evidence** includes a reviewed mapping and reversal plan, attributed source-to-deal examples, two-business parity and independent verification of applicable gates. A conflict keeps the affected records out of subsequent migration.

### R0-REC-D · Restore commercial and financial boundaries

- Review `1e284549` against the [five working tiers](../revenueos/SUBSCRIPTIONS.md). Replace the mixed NGN 75,000 / 765,000 defaults only in a later authorized implementation. Require reviewed version publication and account-wide limits for humans, businesses, AI credits, discovery and storage. Validate all four fixed annual figures at 85% of twelve monthly payments. Enterprise remains negotiated.
- Trace verified registration through a seven-day, one-workspace, one-user, draft-only trial with 300 credits, 30 discovery allowances and no card. Test shared monthly resets, simultaneous use, expiry, renewal, suspension and data-preserving downgrade. Obtain owner decisions on role allocations, add-ons, grace, credit units, refunds and tax.
- Review `69d20248`, `f15c0de8` and `c2f8854d` against the [financial specification](../revenueos/FINANCIAL_ARCHITECTURE.md). Separate subscription receipts, service-unit grants and customer-funded advertising spend. Reconcile external actuals, partial charges, reversals and uncertainties by currency. Use distinct evidence for won deals, invoices, receipts and attributed revenue.
- Retain F2 for new paid actions pending the applicable human approval. Specify F3–F5 mandates independently of AI autonomy. Verify limits, approval versions, concurrent reservations, duplicate settlement, provider delays, fees, FX, stops and refunds. Obtain independent financial review before activation.

**Exit evidence** includes an agreed entitlement matrix, signed-off accounting rules and matched financial fixtures. Unexplained variances block commercial use.

### R0-REC-E · Reintroduce useful work in reviewed increments

Use the preserved master as a source for individual proposals. Review each dependency, migration and caller before adopting a change. Record tests and remaining gaps against the [development stages](../revenueos/DEVELOPMENT_ROADMAP.md) and [release prerequisites](../revenueos/RELEASE_ROADMAP.md). Avoid copying the entire later implementation into the recovered foundation.

| Scope | Candidate work to retain | Evidence needed before acceptance |
| --- | --- | --- |
| R0 and cross-cutting UX | Reconciled docs, proposed design system, accessible shell and theme tokens | Owner decisions on R0-D, R0-E and R0-F. Demonstrate operator parity and stable deep links before retiring interfaces. |
| R1 | Account hierarchy, invitations, administration, MFA, audit and versioned plans | REC-B through REC-D evidence, account onboarding, scoped support, migration rehearsal and recovery |
| R2 | Brain, AI task records and Radar | Register the 28 roles, validate per-activity autonomy, Academy, retrieval, model accounting, supervised missions and simulation boundaries |
| R3 | Deals, offerings, appointments and proposals | Single CRM history, consent, communication review, availability, approved terms and human close |
| R4 | Campaigns, funnels and content drafts | Authorized public forms, source attribution, lead magnets, reviewed content and clearly labelled simulations |
| R5 | Advertising and reporting modules | Verified account connections, spend controls, signal quality, experiments, currency-safe metrics and auditable attribution |
| R6 | Success, voice logs, agency, marketplace and developer records | Consent, client delegation, revocation, real installation and delivery contracts under approved tests |
| R7 | Cache, recovery helpers and readiness tests | Approved infrastructure decisions, tested recovery, accessibility, capacity, privacy, independent review, pilot evidence and explicit release authorization |

Build a tracking sheet from the 189 blueprint activities using the source phase ID, owning division, implementation path, verification result, evidence location, independent reviewer, owner decision and remaining gap. Match new regression scripts to requirements by behavior. Retain original checks until equivalent coverage is demonstrated. Review public content against actual feature readiness before any authorized release.

## Stop conditions and handoff

R0-SEC-F.2C-R2 stays **BLOCKED**. The [complete outstanding blocker register](../revenueos/DECISIONS_AND_BLOCKERS.md) and [historic release gates](../RELEASE_GATES.md) continue to apply, including dependencies, findings, platform and browser qualifications, throttling, image verification, independent geographic review, gateway ordering, key recovery and live provider restrictions. R0-G requires its applicable prerequisites. R0-H remains a separate post-acceptance proposal.

Stop after this preservation checkpoint for owner review. The original checkout and recovered worktree can be examined independently. The next decision is whether to authorize REC-B and its isolated rehearsal scope.
