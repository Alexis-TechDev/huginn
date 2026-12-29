---
name: dfs-testing-qa
description: Set verification discipline for DFS RevenueOS changes. Use when choosing tests, running project checks, writing or reviewing test evidence, or deciding whether work may be called complete.
---

# DFS testing and QA

Read [AGENTS.md](../../../AGENTS.md) and [docs/TESTING_REQUIREMENTS.md](../../../docs/TESTING_REQUIREMENTS.md) first. Choose tests by the risk and type of change. Run only checks the task authorizes.

## Reported vs verified completion

- **Reported completion:** the author says it works.
- **Verified completion:** a named command was run, with its scope and output recorded.
Report the exact check, its result and what it does not cover. Match the strength of each claim to the evidence. If an environment or permission prevents a check, say so; do not imply it passed.

## Existing commands

- Frontend (root `package.json`): `npm run typecheck:workspace`, `npm run lint:workspace`, `npm run build:workspace`, `npm run test:workspace`. Playwright config: `frontend/playwright.config.ts` (`DFS_CHROME_PATH` selects a local Chrome).
- Backend: the repository has base Huginn RSpec files and standalone DFS check scripts under `spec/` that run against a disposable PostgreSQL database. Inspect how each is invoked before running it, and use only disposable test databases, never the persistent local data. Use Linux containers for Ruby because the host Ruby does not match the lockfile.
- Do not install dependencies or change lockfiles to make a check run.

## Required coverage for R1 and later changes

- **Authorization boundaries:** allowed and denied paths for each role, including revoked users and queued work.
- **Cross-tenant isolation:** negative tests that another account or business cannot read, write, export or reach jobs.
- **Financial concurrency and idempotency:** simultaneous reservations, duplicate callbacks, replay, uncertain outcomes and reconciliation.
- **AI boundaries:** prompt-injection from untrusted content, autonomy ceilings (`A0`-`A5`), spend ceilings (`F0`-`F5`), and refusal to self-grant permissions.
- **Regression:** preserved Huginn discovery, geographic admission, CRM versioning and Sellbird draft-only behavior.
- Verify failure and retry paths, not only the happy path.

## Prohibitions

- Do not run security remediation verification, scans or penetration tests while `R0-SEC-F.2C-R2` is BLOCKED. See [DECISIONS_AND_BLOCKERS.md](../../../docs/revenueos/DECISIONS_AND_BLOCKERS.md).
- Never run browser or API tests against live customer accounts or production endpoints. Use synthetic data and local or disposable targets.
- Never send real email, messages or payments from a test. Prospect delivery is mock-only.
- Do not delete or reset test evidence or persistent data to make a run pass.

## Reporting

List commands run, results, skipped checks with reasons, and remaining unverified items. Independent review uses [dfs-code-review](../dfs-code-review/SKILL.md). Completion gates are in [dfs-release-management](../dfs-release-management/SKILL.md).
