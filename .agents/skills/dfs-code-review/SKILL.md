---
name: dfs-code-review
description: Perform an independent, read-only defensive review of a DFS RevenueOS change, report or checkpoint. Use when asked to review, audit or verify work, to compare a diff against its authorization, or to issue a PASS, PASS WITH OWNER NOTES, FAIL or BLOCKED verdict.
---

# DFS independent review

Reviews are **read-only**. Do not edit, format, commit, push, run migrations, run security scans or touch Docker during a review unless the task explicitly authorizes it. Read [AGENTS.md](../../../AGENTS.md) and the relevant files in [docs/revenueos/](../../../docs/revenueos/README.md) first. Security rules are in [dfs-security-governance](../dfs-security-governance/SKILL.md).

## Review procedure

1. **Task adherence.** Restate the authorization and its prohibitions. Compare what was done to what was asked.
2. **Inspect the actual diff,** not the report. Use `git status`, `git diff` and `git diff --stat`, and read changed passages in full.
3. **Classify files.** List modified files, files that should have changed but did not (omitted), and files that changed unexpectedly (out of scope).
4. **Regression risk.** Identify behavior, links, counts and cross-references that the change could break.
5. **Architecture consistency.** Check against [dfs-architecture](../dfs-architecture/SKILL.md): no new competing authority, no greenfield rewrite, workspaces not hardcoded.
6. **Tenant isolation, security and data.** Check authorization, scoping, secrets, consent, payment and AI boundaries. For schema or query changes, check migrations, locking, indexes, backfill and rollback.
7. **Verification evidence.** Confirm each claimed check actually ran, its scope, and what it does not cover. Flag claims stronger than the evidence.
8. **Contradictions and unsupported additions.** Look for invented requirements, silently promoted approvals and weakened holds.
9. **Preservation checks** (read-only):
   - `git rev-parse HEAD` and the unpublished commit count unchanged.
   - Hidden recovery ref and Codex checkpoint refs present (`git for-each-ref refs/recovery refs/codex`).
   - Persistent Docker containers still running (`docker ps`).
   - Separate scratch repository untouched.
   - Historical records, including [docs/PROJECT_PROGRESS.md](../../../docs/PROJECT_PROGRESS.md) history, not altered or deleted.
   - Global configuration files outside the repository not modified.

## Findings and verdicts

Group findings by severity (High, Medium, Low) with exact file and section references. State whether a correction is required before acceptance.

| Verdict | Meaning |
| --- | --- |
| `PASS` | Matches authorization, no findings that need action. |
| `PASS WITH OWNER NOTES` | Acceptable; listed notes need an owner decision or optional polish. |
| `FAIL` | A requirement is violated, a hold is weakened, an unauthorized change exists or evidence contradicts a claim. |
| `BLOCKED` | The review cannot be completed (missing access, missing evidence or an unresolved hold). State what is needed. |

## Keep three states apart

- **Reported completion:** the author says it is done.
- **Verified completion:** a reviewer confirmed it from the actual diff and evidence.
- **Owner acceptance:** the owner formally accepts it.

A reviewer never declares owner acceptance. State "awaiting owner review" and name any remaining open items.

## Report format

1. Overall verdict.
2. Findings by severity with file and section references.
3. Whether any correction is required before owner acceptance.
4. Preservation check results.
5. Confirmation that the review made zero changes.
