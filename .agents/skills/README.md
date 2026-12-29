# DFS RevenueOS shared skill library

Repo-local, agent-agnostic skills for DFS RevenueOS (`Alexis-TechDev/huginn`, branch `dfs-intelligence-v2`). They give Antigravity, Codex and Claude agents one shared set of engineering and governance workflows.

This library was built in **R0-E Steps 1 and 2** and now holds nine skills. It adds working guidance only. It does not authorize implementation, security remediation, installation of tools, R0-F, R0-G, R0-H or any change to the `R0-SEC-F.2C-R2` hold (BLOCKED).

## How agents load these skills

- Each skill is a folder under `.agents/skills/<skill-name>/` containing a `SKILL.md` with YAML frontmatter (`name`, `description`). An agent matches the task to the `description` and then reads only that `SKILL.md`.
- Antigravity and Codex discover `.agents/skills/` directly. Claude-style agents reach the same skills through the pointers in [AGENTS.md](../../AGENTS.md) and [CLAUDE.md](../../CLAUDE.md), or by opening the file path.
- Always read [AGENTS.md](../../AGENTS.md) and [docs/revenueos/README.md](../../docs/revenueos/README.md) first. If a skill and a repository document disagree, the repository document wins and the skill must be corrected.

## Single-source-of-truth rule

Skills **reference** project facts; they do not **copy** them.

- Do not paste pricing tables, division tables, roadmaps, release mappings, integration inventories or status counts into a skill. Link to the owning file in `docs/revenueos/` instead.
- Mutable facts (HEAD, commit counts, test counts, blocker status) belong in [docs/PROJECT_PROGRESS.md](../../docs/PROJECT_PROGRESS.md) and [docs/revenueos/DECISIONS_AND_BLOCKERS.md](../../docs/revenueos/DECISIONS_AND_BLOCKERS.md).
- A skill states a rule and where its authority lives. Update the authority document, not the skill, when a fact changes.

## Skills

| Skill | Status | Scope |
| --- | --- | --- |
| [dfs-documentation-control](dfs-documentation-control/SKILL.md) | Active (Step 1) | Documentation hierarchy, source precedence, classification discipline, preservation of historical records |
| [dfs-architecture](dfs-architecture/SKILL.md) | Active (Step 1) | Architecture decisions and invariants for the existing Rails/PostgreSQL modular monolith |
| [dfs-security-governance](dfs-security-governance/SKILL.md) | Active (Step 1) | Security invariants, autonomy and financial controls, release-gate holds, MCP least privilege |
| [dfs-code-review](dfs-code-review/SKILL.md) | Active (Step 1) | Independent defensive review, verdicts and preservation checks |
| [dfs-rails-engineering](dfs-rails-engineering/SKILL.md) | Active (Step 2) | Rails modular monolith conventions, server-side authorization and guards |
| [dfs-react-engineering](dfs-react-engineering/SKILL.md) | Active (Step 2) | React, TypeScript and Tailwind workspace conventions and visual direction |
| [dfs-database-governance](dfs-database-governance/SKILL.md) | Active (Step 2) | PostgreSQL authority, tenant isolation, migrations and financial data integrity |
| [dfs-testing-qa](dfs-testing-qa/SKILL.md) | Active (Step 2) | Verification discipline, required coverage and test prohibitions |
| [dfs-release-management](dfs-release-management/SKILL.md) | Active (Step 2) | Stage and release gates, Definition of Done, Git and environment preservation |

An active skill is guidance only. It does not authorize the work it describes.

## Relationship to the global libraries (non-destructive)

- The global router skill at `C:\Users\alexi\.agents\skills\dfs-engineering\` and the catalog at `C:\Users\alexi\.codex\dfs-tools\agentic-awesome-skills\` remain unchanged and are not copied here. They are outside the repository and may be absent on another machine.
- These repo skills are adapted from the global router's rules and the global DFS engineering instructions, with tool-specific wording removed. Where a generic upstream skill conflicts with the project, the project wins. In particular, the upstream `backend-dev-guidelines` skill is Prisma/TypeScript-oriented and must not override Ruby on Rails and PostgreSQL conventions (see [dfs-architecture](dfs-architecture/SKILL.md)).
- Using a global skill is optional and read-only guidance. Review any command or example before running it.

## Maintenance

- Add or change a skill only with owner authorization and record the change in [docs/PROJECT_PROGRESS.md](../../docs/PROJECT_PROGRESS.md).
- Installing, connecting or configuring any plugin, MCP server or extension is governed by the R0-E skills and plugin evaluation process in [docs/revenueos/DESIGN_BRIEF.md](../../docs/revenueos/DESIGN_BRIEF.md). Nothing in this library installs or enables anything.
