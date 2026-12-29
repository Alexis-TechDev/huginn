---
name: dfs-release-management
description: Govern DFS RevenueOS stage, release and checkpoint progression. Use when planning or reporting work against the release roadmap, checking Definition of Done, deciding whether a gate may advance, or handling Git, publication or environment preservation.
---

# DFS release management

Read [AGENTS.md](../../../AGENTS.md), [RELEASE_ROADMAP.md](../../../docs/revenueos/RELEASE_ROADMAP.md), [DEVELOPMENT_ROADMAP.md](../../../docs/revenueos/DEVELOPMENT_ROADMAP.md) and [DECISIONS_AND_BLOCKERS.md](../../../docs/revenueos/DECISIONS_AND_BLOCKERS.md) first. Do not copy their tables here; read them for current mappings and status.

## Structure

- Eight releases (`R0`-`R7`) over 18 stages (`0`-`17`). The roadmaps own the mapping. A stage number allocates scope; it grants no authorization, rollout or security acceptance.
- Checkpoints inside R0 (`R0-A` to `R0-H`) are listed in the release roadmap. Work on one only when the owner authorizes it.
- Do not charge customers for unavailable features. Start pilots only when a capability passes its gates.

## Definition of Done

A module is not done because its interface works. All twelve items in [PRODUCT_REQUIREMENTS.md](../../../docs/revenueos/PRODUCT_REQUIREMENTS.md) apply: functional implementation, authorization, tenant isolation, security, financial integrity, AI safety, regression, documentation, accessibility, recovery, independent review and release readiness. Gather evidence for each. Report unmet items instead of skipping them.

## Advancing a gate

1. Confirm prerequisites and open blockers in the blockers document.
2. Collect verification evidence ([dfs-testing-qa](../dfs-testing-qa/SKILL.md)) and an independent review ([dfs-code-review](../dfs-code-review/SKILL.md)).
3. Record results in [docs/PROJECT_PROGRESS.md](../../../docs/PROJECT_PROGRESS.md) without altering history.
4. Ask for explicit owner approval. Never advance a phase, release or publication on your own. A reviewer's PASS is not owner acceptance.

## Git and environment preservation

- No commit, push, merge, rebase, reset, checkout of another branch, branch deletion, tag, stash or clean without explicit owner authorization. Do not merge to `master`.
- Preserve the branch, HEAD, unpublished commits, the hidden recovery ref (`refs/recovery/local-only/...`), the Codex checkpoint refs, the persistent local Docker containers, images and volumes, backup evidence, and the separate scratch repository. Do not copy from or merge the scratch repository.
- No Docker cleanup, prune, rebuild or restart of persistent resources. No deployment.
- Before and after any task, record `git rev-parse HEAD`, `git status` and the preserved refs.

## Active holds

- `R0-F` (public documentation and publishing), `R0-G` and `R0-H` (post-acceptance consolidation) are not authorized unless the owner says so. `R0-H` needs verified backup and restore, an approved merge and an explicit inventory before anything is deleted.
- `R0-SEC-F.2C-R2` is BLOCKED. Security acceptance, publication and deployment stay on hold. See [dfs-security-governance](../dfs-security-governance/SKILL.md).
- Live providers, prospect delivery, paid AI and payment activation each need separate approval.
