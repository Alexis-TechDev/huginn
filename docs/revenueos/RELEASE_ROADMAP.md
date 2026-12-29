# Release roadmap

**Eight releases (`R0`–`R7`) are `Approved`.** The 15 December 2026 Appendix's mention of "seven progressive release milestones" is a **`Superseded`** counting error (corrected by the 21 December 2026 Reconciliation Supplement). Under owner-approved decision **C1**, the table below adopts the Supplement’s eight-release stage mapping as the **working baseline** (pending final detailed release-scope acceptance). Earlier thematic descriptions in Appendix §30 and preliminary draft groupings remain preserved for provenance only (`Superseded` where stage ranges differ).

Releases require dependent stage evidence, independent review where required, owner acceptance and applicable [hold clearance](DECISIONS_AND_BLOCKERS.md). Do **not** charge customers for unavailable features.

| Release | Working stages (`C1`) | Working scope and pilot tier | Release prerequisites (`Proposed`) |
| --- | --- | --- | --- |
| R0 | 0–1 | Stabilized local baseline, reconciled product, architecture, design and public-doc handoff | Preserve all commits and operating data; close applicable foundation/security gates and approve transition plan. |
| R1 | 2–4 | Multi-tenant SaaS foundation, platform administration, subscriptions, billing and financial governance | Reviewed tenancy migration, cross-account denial, consistent auth, entitlement policy and verified financial governance. |
| R2 | 5–7 | AI foundation, Business Brain, Academy, onboarding, Mission Control and discovery (**internal pilot**) | Approved pilot scope, controlled knowledge retrieval, AI safety tests and independent geographic admission evidence. |
| R3 | 8–9 | CRM, engagement, products, appointments and conversion (**early commercial pilot: 2–5 paying customers only after gates**) | Consent and human-control verification, approved scheduling and proposals, resolved channel-specific blockers and commercial gates. |
| R4 | 10–11 | Inbound marketing, funnels, lead magnets and AI Content Studio (**broader pilot: 10–20 customers**) | Approved publication controls, attribution, licensing checks and pilot feedback validation. |
| R5 | 12–13 | Controlled advertising, revenue intelligence and optimization | Approved customer-owned ad accounts, budget ceilings, lag-buffer reconciliation and verified metric lineage. |
| R6 | 14–15 | Customer success, voice, agency, marketplace and developer platform | Approved lifecycle/voice consent and policy, delegation boundaries, revocation and scoped API contracts. |
| R7 | 16–17 | Comprehensive readiness verification and controlled commercial launch | Signed-off security, privacy, financial, capacity and restore evidence, monitored rollout plan and explicit deployment approval. |

## R0 checkpoint dependencies

- **R0-A** (`8d0d5e83`): Recorded local engineering baseline.
- **R0-B** (`20975d8a` / `ae0db3a7`): Local geographic admission guard evidence; **independent unseen holdout remains outstanding**.
- **R0-C**: Open communication gateway claim-versus-revision lock-order correction (required before live delivery).
- **R0-D**: Reconciled 14-document inventory aligned with Consolidated Master Blueprint v1.0 (`C1`–`C10`); **final acceptance awaits owner review**.
- **R0-E**: Architecture, UI/UX design system and formal **Skills & Plugin Evaluation Governance** ([design brief](DESIGN_BRIEF.md)); **requires separate authorization**.
- **R0-F**: Public documentation creation (`docs/public/`, deferred from R0-D; website/docs/legal scope outlined in [design brief](DESIGN_BRIEF.md)); **requires separate authorization**.
- **R0-SEC-F.2C-R2**: **`BLOCKED`** security remediation checkpoint (its `R2` suffix denotes the security workflow round and is distinct from product release **R2**).
- **R0-G**: Final R0 acceptance gate requiring closure of applicable security and documentation gates. **Exact scope and ordering remain `Unresolved`.**
- **R0-H (`Proposed` post-acceptance consolidation only):** Permitted **only after** R0 acceptance and separate owner authorization. Preconditions require: (1) verified backup and restore, (2) approved main branch merge, (3) explicit inventory of obsolete branches and Docker resources, and (4) explicit owner approval before any deletion. **No deletion, branch consolidation, push or deployment now.**
