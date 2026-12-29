# Development roadmap

The **18 stage names and sequence (Stages 0–17)** are **Approved**. Dependencies, scope slices, sub-phases and acceptance criteria below are **Proposed** working baselines subject to owner review. The provisional **9–12 month** estimate is **Proposed / Unverified** and carries no schedule guarantee. See [release mapping](RELEASE_ROADMAP.md) (`C1`).

**Core delivery rules (`Approved`):**
- Security applies throughout every stage — it is **never** postponed to Stage 16.
- **Do not charge customers for unavailable features.**
- Validate pilots early whenever individual capabilities pass their respective release gates rather than waiting for all 42 divisions.

## Stage 0 continuity note

In the preserved 15 December 2026 Appendix, Stage 0 references to `Phase 4B.3B.3` and Appendix §33 (`RevenueOS Transition and Architecture Gap Audit` as the immediate next step) are **partially `Superseded`** by subsequent local checkpoints on `dfs-intelligence-v2`: completed local baselines [R0-A](../reports/REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) (`8d0d5e83`) and [R0-B](../reports/REVENUEOS_R0B_GEOGRAPHIC_ADMISSION_GUARD_REPORT.md) (`20975d8a`), dependency remediation commits `R0-SEC-F.1`/`F.2`/`F.2B`/`F.2C-A` (`HEAD 18157856`), blocked `R0-SEC-F.2C-R2`, and this R0-D inventory. However, the **R0-B independent geographic holdout** and **R0-C communication gateway lock-order correction** remain open Stage 0 blockers.

| Stage | Approved name | Dependencies (`Proposed`) | Deliverable and acceptance criterion (`Proposed`) |
| ---: | --- | --- | --- |
| 0 | Foundation and stabilization | Preserved V2 baseline, local evidence and access gates | Inventory recovery and compatibility. Resolve applicable stabilization blockers (`R0-B` holdout, `R0-C` lock order, `R0-SEC-F.2C-R2`) and retain signed-off test, restore and security evidence. |
| 1 | Architecture and product transition | Stage 0 evidence and reconciled plan | Approved scope, authority, identity transition, migration and design brief (`R0-D`, `R0-E`, `R0-F`). Review technical, data and operational decisions before implementation. |
| 2 | Multi-tenant SaaS foundation | Identity and migration decisions | Accounts, workspace membership, delegated roles and baseline privacy. Rehearse original workspace migration and prove tenant and job isolation. |
| 3 | Platform administration and subscriptions | Account authority | Privileged administration, feature registry, plans, entitlements and trial. Verify role boundaries, plan versions, seat caps, expiry and quota contention. |
| 4 | Billing and financial governance | Subscription policy, approved financial design | Adapter contract, verified settlement, ledger, budgets and controls. Complete replay, uncertainty, reconciliation and independent financial checks. |
| 5 | AI foundation | Workspace isolation, budget and capability rules | Model routing, AI grants, role controls, reservations, **Business Brain**, **AI Training Academy** (`C2`) and evaluation. Demonstrate scoped fallback, redacted evidence and revoked-access denial. |
| 6 | Business onboarding and Mission Control | Identity, AI, business configuration | Blueprint, AI business assessment, objectives, reviewed missions and workflow orchestration. Verify versioned approvals, simulation and escalation. |
| 7 | Discovery and opportunity intelligence | Target policies, provenance, admission review | Research, discovery, Opportunity Radar, qualification and opportunity workflows. Verify source rights, deduplication and independent geographic holdout. |
| 8 | CRM and engagement | CRM integrity, consent, channel rules and automation approval | CRM workflows, playbooks, communication, AI sales and nurture. Verify pauses, takeover, approval revisions, uncertainty handling and applicable gateway blocker closure. |
| 9 | Products, appointments and conversion | CRM, approved offer and scheduling boundaries | Catalogue, booking and proposal workflows. Verify terms, appointment conflicts, authorization and rollback paths. |
| 10 | Inbound acquisition and funnels | CRM, consent, publish control and attribution | **Marketing Command Centre** (`C2`), funnels, landing pages and lead magnets. Trace a voluntary form submission to CRM and respect permission and deletion handling. |
| 11 | Content and marketing | Funnel metrics, approved brand and asset policies | Content Studio and marketing campaigns. Review licensing, approvals and attribution across supported channels. |
| 12 | Advertising | Approved customer-owned provider accounts, budgets and campaign evidence | Advertising pilot within reviewed limits. Verify billing and actuals reconciliation, pause and provider failure handling. |
| 13 | Revenue optimization | Verified outcomes, attribution and financial data | Experiments, revenue intelligence and leadership reporting. Verify metric lineage and reproducible comparisons. |
| 14 | Customer success and voice | Lifecycle data and voice policy and eligibility | Customer success journeys and bounded voice pilot. Verify recording consent, handoff, retention and channel vetoes. |
| 15 | Agency, marketplace and developer platform | Account delegation, scoped APIs and extension review | Agency and client workflows, marketplace and developer contracts. Verify isolation, revocation, audit and client branding. |
| 16 | Comprehensive readiness verification | Accepted preceding scope and independent test access | Review security, privacy, recovery, accessibility, financial reconciliation, release image, load and operational monitoring with evidence. |
| 17 | Launch and continuous improvement | Application and infrastructure gates accepted, explicit launch authorization | Rehearsed rollout, rollback and monitoring. Activate only approved capabilities and track operational evidence and improvements. |

## Controlled 13-step development lifecycle (`Proposed` — Appendix §27)

1. Approved requirements → 2. Architecture and impact assessment → 3. Implementation prompt → 4. Local implementation → 5. Automated tests → 6. Security and regression tests → 7. Implementation report → 8. Independent review → 9. Correction if required → 10. Approved checkpoint → 11. Authorized publication → 12. Staging acceptance → 13. Production release authorization.

A failed independent review blocks the affected release until resolved or formally accepted with appropriate restrictions. Completion requires satisfying the 12-item Definition of Done in [product requirements](PRODUCT_REQUIREMENTS.md).

## Development operating guidance & historical model strategy (`C8`)

- **Historical / `Superseded` (Codex-era):** Consolidated Master Blueprint Appendix §29 (`GPT-6.2 Medium/High`, `Astra Pro`) and Appendix §33 model recommendations reflect an earlier Codex/Astra workflow and are retained strictly as historical provenance.
- **Current project operating guidance (separate from product architecture):** Do **not** hard-code any permanent Antigravity or vendor-specific model requirement into DFS RevenueOS product architecture. Assign development reasoning effort proportionally to task complexity and risk (routine documentation/standard changes vs. high-risk architecture, migrations, tenant isolation, financial authorization, AI orchestration and security corrections), preserve independent review gates, and follow the formal R0-E Skills & Plugin Evaluation Process in [design brief](DESIGN_BRIEF.md) without installing or connecting tools during R0-D.

Preserve legacy phase evidence in the [previous roadmap](../DEVELOPMENT_ROADMAP.md) (legacy forward phases `4B.3C`–`9` are **Superseded** as the forward plan). A stage number allocates future scope; it confers no rollout or security acceptance.
