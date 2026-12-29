---
name: dfs-architecture
description: Make and review DFS RevenueOS architecture decisions. Use for design trade-offs, new modules or integrations, data-model or boundary changes, and any proposal that could add a new authority, rewrite existing code or alter tenant, financial or communication boundaries.
---

# DFS architecture decisions

Read [AGENTS.md](../../../AGENTS.md), [docs/revenueos/README.md](../../../docs/revenueos/README.md), [PRODUCT_SPECIFICATION.md](../../../docs/revenueos/PRODUCT_SPECIFICATION.md) and [IMPLEMENTATION_STATUS.md](../../../docs/revenueos/IMPLEMENTATION_STATUS.md) before proposing anything. Architecture choices are proposals until the owner records them.

## Decision workflow

1. **Discover context.** Inspect repository instructions, existing code, lockfiles, the working tree and the relevant `docs/revenueos/` owner document. Read only what the task needs.
2. **State the requirement and constraints.** Cite the owning document and its classification. Do not build on an Unresolved item as if it were decided.
3. **Check existing capability first.** Prefer reusing an implemented path (see the implementation matrix). Partial means a boundary exists, not that the division is done.
4. **List options with trade-offs.** Compare at least the minimal extension of existing code against any alternative. Cover data, security, tenant isolation, operations, recovery, cost and reversibility. Prefer free and open-source choices that fit.
5. **Recommend one option and its verification.** Name tests, rehearsals and review gates. Note what stays unverified.
6. **Record the decision** in the appropriate project record only after owner approval. Do not edit approved specifications silently.

## Invariants

- **Foundation:** the existing `Alexis-TechDev/huginn` Rails and PostgreSQL modular monolith with the React, TypeScript and Tailwind workspace. No greenfield rewrite, no replacement framework and no unnecessary microservices. Preserve working behavior and historical evidence.
- **Single authorities:** Rails and Devise own identity and sessions. PostgreSQL owns product records, audit and accounting evidence. Do not add a competing authentication, CRM, entitlement or financial authority. External providers return evidence and act only through RevenueOS policy.
- **Huginn:** keep scheduled discovery and collection under controlled capabilities. Generic Huginn tooling is not a business-isolated AI sandbox.
- **Sellbird:** stays an isolated, draft-only service. Rails keeps approvals, sends and CRM. No live bridge or live sending without separate authorization.
- **Hierarchy:** Platform Administration, Customer Account, Business Workspace and AI Workforce, with Platform Administration as a separate privileged portal over the same identity system, not a duplicate one.
- **Workspaces:** DFS DevForge and Alexis Prime Properties are ordinary business workspaces. Do not hardcode their identifiers, markets or rules into platform logic, and do not extend the current `devforge`/`properties` assumptions.
- **Infrastructure candidates** (Redis-compatible jobs, object storage, row-level security, vector retrieval, credential vault, PWA) are Proposed or Unresolved. Do not adopt one without an architecture decision.
- **Candidates only:** named providers are not approved runtime dependencies. See [INTEGRATIONS.md](../../../docs/revenueos/INTEGRATIONS.md).
- **Scope of work:** stage allocation comes from [DEVELOPMENT_ROADMAP.md](../../../docs/revenueos/DEVELOPMENT_ROADMAP.md) and [RELEASE_ROADMAP.md](../../../docs/revenueos/RELEASE_ROADMAP.md). A stage number allocates scope; it does not authorize work.

## Upstream skill caution

The upstream `agentic-awesome-skills` `backend-dev-guidelines` skill is Prisma and TypeScript oriented. It **must not** override Ruby on Rails and PostgreSQL conventions here. Use upstream generic skills only as optional reading, translate ideas to the repository's actual stack, and prefer the project's existing patterns.

## Out of scope

Choosing, installing or connecting tools is governed by the R0-E evaluation process in [DESIGN_BRIEF.md](../../../docs/revenueos/DESIGN_BRIEF.md). Security rules live in [dfs-security-governance](../dfs-security-governance/SKILL.md). Documentation labelling lives in [dfs-documentation-control](../dfs-documentation-control/SKILL.md).
