# DFS RevenueOS — R0-E Skills, Tooling & MCP Governance Evaluation

**Checkpoint:** R0-E Step 4 (**Documentation & governance only — zero tools, plugins, or MCP servers installed, connected, purchased, activated, or configured**)
**Classification:** Governance process is **`Approved`** ([DESIGN_BRIEF.md](../DESIGN_BRIEF.md), `C9`); tool classifications and phased schedule below are **`Working Baseline / Proposed`** pending per-tool owner authorization.
**References:** [.agents/skills/README.md](../../../.agents/skills/README.md), [DESIGN_BRIEF.md](../DESIGN_BRIEF.md), [DECISIONS_AND_BLOCKERS.md](../DECISIONS_AND_BLOCKERS.md), [dfs-security-governance](../../../.agents/skills/dfs-security-governance/SKILL.md).

---

## 1. Active Repo-Local Skill Library (Verified — 9 Skills)

All 9 project-specific, agent-agnostic skills live under `.agents/skills/` and follow the Single-Source-of-Truth Rule (referencing `docs/revenueos/` without duplicating mutable specs):

| Scope | Active Skills (`.agents/skills/`) |
| --- | --- |
| Core Governance (R0-E Step 1) | `dfs-documentation-control`, `dfs-architecture`, `dfs-security-governance`, `dfs-code-review` |
| Engineering & Delivery (R0-E Step 2) | `dfs-rails-engineering`, `dfs-react-engineering`, `dfs-database-governance`, `dfs-testing-qa`, `dfs-release-management` |

**Non-destructive relationship to global skills:** Global skills outside the repository (`C:\Users\alexi\.agents\skills\{dfs-engineering,design-dna,dfs-markitdown,unslop}` and `C:\Users\alexi\.codex\dfs-tools\agentic-awesome-skills\`) remain untouched and optional read-only guidance. Upstream generic guides (notably Prisma/TypeScript `backend-dev-guidelines`) never override repo-local Rails/PostgreSQL skills.

---

## 2. Formal Tooling & MCP Classification Matrix (`Working Baseline / Proposed`)

Availability, connection state, licensing, and runtime approval remain **`Unverified Assumption`** until verified during separately authorized activation. No third-party tool is granted write, push, or live-account access by this matrix.

| Tool / Skill / MCP | Category | Classification | Needed Phase | Security, Cost & Authorization Notes |
| --- | --- | --- | --- | --- |
| **GitHub** (plugin / CLI) | Source control & PR review | **Required** | R0-E / R1+ | Read-only PR/diff inspection first; zero push/merge without explicit owner approval. (`gh` binary currently absent on host PATH.) |
| **Context7** | Framework/library docs MCP | **Required** | R0-E / R1+ | Send only public library names, lockfile versions (`Rails 8.1.4.1`, `React 19.2.9`, `Tailwind 4.3.5`), and public questions; zero private code or secrets. |
| **Docker** (local CLI) | Linux Rails/PG runtime & tests | **Required** | R1+ | Mandatory for Ruby `4.0.10` + PG `18` test isolation; **never** modify or prune the 3 persistent `dfs-local-persistent-*` containers or `huginn-lead-local_*` volumes. |
| **Playwright** (repo-local) | E2E & accessibility testing | **Required** | R1+ | Already in root `package.json`; run strictly against disposable/local synthetic instances, never live accounts or production. |
| **Chrome DevTools** | UI & performance inspection | **Recommended** | R1 prep | Isolated browser profile only; no authenticated personal/production sessions. |
| **Figma** | Design systems & prototyping | **Recommended** | R0-E / R1 | Read-only design inspection & token handoff; requires owner approval before connecting MCP. |
| **Design DNA** | Token & style analysis skill | **Recommended** | R0-E | Already present as read-only global skill; no external connection required. |
| **Bruno** (preferred over Postman) | Local Git-friendly API testing | **Recommended** | R1 prep | Local offline collections (no cloud sync of tokens/headers); preferred over cloud-synced Postman. |
| **Semgrep** *(+ Brakeman)* | SAST / security scanning | **Required (Held)** | Post-hold | **Strictly held under `R0-SEC-F.2C-R2` (`BLOCKED`).** Do not run until explicit owner unblock authorization. |
| **Mobbin** | UX pattern research | **Optional** | R0-E | Scoped read-only pattern research only; verify account/cost before use. |
| **Notion** | Durable project knowledge | **Optional** | R1+ | Never store secrets, customer PII, or private security reports; explicit owner approval before connecting. |
| **Sentry** | Error & performance monitoring | **Optional** | R2+ | Requires strict PII/header scrubbing and licensing/hosting review before adoption. |
| **Firecrawl** | Public web extraction | **Deferred** | R2+ | Public URLs only; check credit costs and obtain approval before paid usage. |
| **OpenSEO** | SEO measurement | **Deferred** | R4+ | Deferred until inbound/marketing stages; requires cost & scope approval. |
| **Defense Factory** | Security workflow tooling | **Deferred** | Post-hold | Held pending `R0-SEC-F.2C-R2` resolution and overlap evaluation with Semgrep/Brakeman/Trivy. |
| **CodeRabbit** | Automated PR review | **Deferred** | R1+ | Evaluate privacy/code-sharing terms before connecting to private repository. |
| **Superpowers** | Generic workflow bundle | **Not Needed** | — | Superseded by the tailored 9-skill `.agents/skills/dfs-*` library (avoids overlapping/conflicting rules). |
| **AppDeploy / Railway / Render** | Cloud hosting & deployment | **Deferred** | R7 / Launch | Deployment remains strictly **ON HOLD**; evaluate only after Stage 16 readiness gates. |

---

## 3. Least-Privilege & Security Governance Rules (`Approved`)

1. **Firebase MCP Lock:** Keep Codex's global Firebase MCP server strictly restricted to **`firebase_list_projects`** (`--tools firebase_list_projects` and `enabled_tools = ["firebase_list_projects"]`). Do not expand tools or mirror into Antigravity without explicit owner approval.
2. **Antigravity MCP Config Preservation:** `C:\Users\alexi\.gemini\config\mcp_config.json` remains unchanged (empty `mcpServers`) until per-tool owner authorization is granted.
3. **Zero Write / Live-Account Scope:** No third-party MCP or plugin may receive production credentials, live customer mailboxes, payment tokens, or Git push/merge authority.
4. **Secret Hygiene:** Never pass `.env*`, `master.key`, `auth.json`, DPAPI backups, or private security evidence to any remote MCP server or external tool.
5. **Backup Before Config Change:** Explain any future persistent global configuration change, back up the existing config first, and record the approval in `docs/PROJECT_PROGRESS.md`.

---

## 4. Phased Tooling Activation Schedule (`Working Baseline / Proposed`)

Each phase requires explicit owner authorization prior to installing or connecting any listed tool:

| Phase | Timing | Candidate Tools to Authorize | Scope Boundary |
| --- | --- | --- | --- |
| **Phase 1** | R0-E (Read-only design & docs) | `Context7`, `Figma` *(+ existing local `design-dna`)* | Strictly read-only documentation lookup and design token/component inspection. |
| **Phase 2** | R1 Preparation (Stages 2–4) | `Playwright` (repo-local), `Chrome DevTools` (isolated profile), `Bruno` (offline collections), `GitHub` (read-only PR review) | Local/disposable Docker targets and synthetic fixtures only; zero live providers or pushes. |
| **Phase 3** | Post-Hold & R2+ | `Semgrep` / `Brakeman` (only after `R0-SEC-F.2C-R2` unblock), `Sentry` (with PII scrubbing), `Firecrawl` (public URLs, Stage 7+), `OpenSEO` (Stage 10+) | Requires closed security hold and per-tool licensing, privacy, and cost sign-off. |
