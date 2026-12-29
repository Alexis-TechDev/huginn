---
name: dfs-rails-engineering
description: Apply Ruby on Rails conventions to the existing DFS RevenueOS modular monolith. Use for backend work on models, controllers, services, jobs, Huginn agents, authorization, financial or communication guards, or when upstream generic backend guidance (Node, Prisma) might override Rails practice.
---

# DFS Rails engineering

Read [AGENTS.md](../../../AGENTS.md), [dfs-architecture](../dfs-architecture/SKILL.md) and [IMPLEMENTATION_STATUS.md](../../../docs/revenueos/IMPLEMENTATION_STATUS.md) first. Inspect the existing code, lockfile and working tree before changing anything. Backend changes need explicit authorization; otherwise stay read-only.

## Stack and conventions

- Work inside the existing `Alexis-TechDev/huginn` Rails application on PostgreSQL. Follow the patterns already in `app/models`, `app/services`, `app/controllers` and `app/jobs`. Prefer small, focused changes and simple descriptive names. Reuse existing components; avoid rewrites.
- **Do not introduce** Node or Prisma backends, a second ORM, a competing authentication system, or a competing CRM, entitlement or financial authority. The upstream `agentic-awesome-skills` `backend-dev-guidelines` skill is Prisma/TypeScript oriented and never overrides these rules.
- **Preserve** Devise authentication and sessions, business memberships, Huginn discovery and scheduling, and the Sellbird draft-only adapter boundary. Do not hardcode `devforge` or `properties`; pilot businesses are ordinary workspaces.
- Keep long-running or external work in jobs. Do not hold database row locks during network calls. Follow the documented lock ordering in [docs/SECURITY_POLICY.md](../../../docs/SECURITY_POLICY.md).

## Authorization and guards (server side only)

- Enforce account and business scope and roles in the backend on every read, write, job and export. Never trust client checks, hidden fields or UI state. Recheck eligibility at execution time, not only at request time.
- AI autonomy (`A0`-`A5`) and financial autonomy (`F0`-`F5`) are independent. The stricter applies. `F2` (manual approval) is the default for new paid actions. Definitions: [AI_WORKFORCE.md](../../../docs/revenueos/AI_WORKFORCE.md), [FINANCIAL_ARCHITECTURE.md](../../../docs/revenueos/FINANCIAL_ARCHITECTURE.md). Thresholds and per-role caps are Unresolved; do not invent them.
- Financial and communication guards must be deterministic: server-authoritative amounts, idempotency, version-bound approvals, reconciliation, and fail-closed behavior. AI never receives payment tokens and cannot raise limits.
- Treat external and retrieved content as untrusted data. Validate and sanitize at trust boundaries.

## Holds

- No changes to authentication or permissions, live communication delivery, payment operations or provider activation without explicit owner authorization. Prospect delivery stays mock-only.
- Do not change dependencies or lockfiles. `R0-SEC-F.2C-R2` is BLOCKED; see [DECISIONS_AND_BLOCKERS.md](../../../docs/revenueos/DECISIONS_AND_BLOCKERS.md). The open communication gateway lock-order issue (R0-C) stays open until separately authorized.
- Never print or commit secrets. Schema changes follow [dfs-database-governance](../dfs-database-governance/SKILL.md).

## Before claiming completion

Run the relevant checks and report exactly which ran. See [dfs-testing-qa](../dfs-testing-qa/SKILL.md). Independent review follows [dfs-code-review](../dfs-code-review/SKILL.md).
