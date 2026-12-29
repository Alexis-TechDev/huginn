---
name: dfs-documentation-control
description: Govern DFS RevenueOS documentation. Use when creating, editing, reviewing or citing anything under docs/ or docs/revenueos/, AGENTS.md, CLAUDE.md or PROJECT_PROGRESS.md, or when deciding whether a statement is approved, proposed, unverified, unresolved or superseded.
---

# DFS documentation control

Read [AGENTS.md](../../../AGENTS.md) and [docs/revenueos/README.md](../../../docs/revenueos/README.md) first. This skill points to the documents; it does not restate their contents.

## Authority and precedence

1. The 21 December 2026 Reconciliation Supplement of the Consolidated Master Blueprint v1.0 outranks conflicting or obsolete material in the 15 December 2026 appendix. Neither authorizes implementation, security testing, publication or deployment.
2. The 14-document `docs/revenueos/` hierarchy is the working structure. The index and source hierarchy live in [docs/revenueos/README.md](../../../docs/revenueos/README.md). Do not create parallel folders, `docs/public/` or a second index.
3. Committed engineering records (R0-A, R0-B in `docs/reports/`), the V2 documents, Git and lockfiles keep their own scope. [docs/MASTER_BLUEPRINT.md](../../../docs/MASTER_BLUEPRINT.md) and legacy V2 specifications are historical provenance. `AGENTS.md` and `CLAUDE.md` carry non-destructive pointers only.
4. Each topic has one owning document (see the "Where to find each requirement" table in the README). Edit the owner; link from elsewhere.

## Classification discipline

Label every requirement with exactly one state, using the legend in [docs/revenueos/README.md](../../../docs/revenueos/README.md):

| Label | Use for |
| --- | --- |
| Approved | Owner-approved direction, boundary or active governance hold. Not a claim that it is built or verified. |
| Working Baseline / Proposed | Planning baseline, working prices, targets, structure or recommendation awaiting validation or sign-off. |
| Candidate (Proposed) | A named provider or tool listed for consideration only. Never activated, configured, licensed or approved for runtime. |
| Unverified Assumption | Claim, target, scenario or capability with no current runtime, legal, financial or independent evidence. |
| Unresolved / Blocked | Open decision, missing parameter or held checkpoint that needs an explicit owner, legal, accounting or architecture decision. |
| Superseded | Older wording or figures kept only for provenance. |

## Rules

- Never promote a commercial assumption (prices, quotas, add-ons, margins, scenarios, pilot targets) to Approved without a recorded owner decision. Pilot targets are non-binding and not promises.
- Do not invent missing requirements, role caps, thresholds, grace periods, tax or refund rules. Record them as Unresolved.
- Keep the lead-scoring rubric exactly as documented. Do not normalize it.
- Do not put private security evidence, secrets, counts that expose exploitability, or the contents of private continuity reports into public documentation. Summaries already in [DECISIONS_AND_BLOCKERS.md](../../../docs/revenueos/DECISIONS_AND_BLOCKERS.md) may be linked, not expanded.
- Never delete, rewrite or reorder historical entries in [docs/PROJECT_PROGRESS.md](../../../docs/PROJECT_PROGRESS.md) or phase reports. Add new entries only, with evidence and blockers.
- Do not claim a feature works without a test or evidence of record. Match each claim to its evidence. State what was not verified.
- Do not edit documentation to hide or weaken a hold. `R0-SEC-F.2C-R2` stays BLOCKED until the owner records otherwise in the blockers document.
- Documentation work needs an authorization. Absent explicit approval, stay read-only. Do not commit or push documentation.

## Before finishing a documentation change

1. Check relative links and headings resolve.
2. Check that counts quoted in prose match the tables they describe.
3. Confirm only the intended files changed with `git status` and `git diff --stat`.
4. Report what changed, what was checked and what remains open.
