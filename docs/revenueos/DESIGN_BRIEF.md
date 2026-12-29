# UI/UX design brief

## Product direction (`Approved` — no production UI work in R0-D)

Use premium metallic gold accents, charcoal and obsidian dark surfaces, warm white and ivory light surfaces, restrained emerald success states and blue information states. Establish elegant typography, consistent iconography, subtle depth and gradients, and generous spacing. Design for desktop, tablet and mobile with Light, Dark and System appearance settings and distinct customer workspace and platform administration navigation. **Exact design token values, contrast ratios, typography scale and component specs remain `Unresolved` and belong to separately authorized R0-E.**

The [legacy guidelines](../UI_UX_GUIDELINES.md) and [proposed tokens](../../designs/design-tokens.json) use a dark navy palette that is **Superseded** for RevenueOS. The [dashboard](../../designs/dashboard.svg), [Academy](../../designs/training-academy.svg) and [communications](../../designs/communication-center.svg) concepts inform layout and continuity. Product direction follows [R0-A](../reports/REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) and Consolidated Master Blueprint v1.0. The existing UI remains a baseline for comparison.

## Experiences to brief for R0-E

| Experience | User tasks and design considerations |
| --- | --- |
| Customer account | Workspace portfolio, members, plans, usage and billing. Show account scope, shared allowance and workspace-specific permissions. |
| Business workspace | Objectives, Mission Control, opportunity and acquisition, CRM and engagement, workforce and knowledge, reporting and settings. Use a clear workspace switch, filter scopes, priority tasks and preserved navigation context. |
| Platform administration | Account oversight, entitlement and provider operations, controls, finance and security. Show privileged context, audit history and clear confirmation for high-impact actions. |
| Public website | Build scope **Approved** (see Public Platform inventory below). Creation deferred to separately authorized **R0-F**; final IA and copy require owner and legal review. |

Design dashboards around actionable state, such as work awaiting approval, stale integrations, exception queues, budget reservations and retention risk. Distinguish verified, estimated, simulated and unavailable values with visible scope, currency and freshness. Permission state should explain the next legitimate action with minimal copy. Keep dense views usable on tablets and mobile with layered details and accessible table or card patterns.

Prototype the workspace shell, theme controls, navigation, scoped dashboards, tables, forms, KPI components, timeline, status cues, approval preview, empty/loading/error states and recovery. Document focus order, semantic labels, keyboard controls, color contrast, zoom and reflow, reduced motion, and chart text alternatives. Trace components to available data and planned contracts using [frontend readiness](../FRONTEND_READINESS.md) and the [implementation matrix](IMPLEMENTATION_STATUS.md).

## Public platform scope (deferred to separately authorized **R0-F**)

Public documentation and website scope are **Approved** as part of the build plan (Master Blueprint Appendix §§22–25). **No `docs/public/` directory or public site files are created in R0-D.** Specific page structures and copy remain **Proposed**; legal documents remain **Unresolved** pending professional legal review before commercial launch. Public documentation must clearly distinguish available features from beta and future roadmap capabilities and must never expose private credentials, internal vulnerability details, customer records or sensitive infrastructure details.

- **22 Public website pages (`Proposed`, Appendix §24):** Home, About, Features, AI Workforce, How It Works, Solutions, For Small Businesses, For Agencies, For Enterprises, Pricing, Integrations, Security, Documentation, Blog, Case Studies, Contact Sales, Help Centre, System Status, Roadmap, Changelog, Register, Sign In.
- **27 Public documentation navigation sections (`Proposed`, Appendix §22):** Introduction, Getting Started, Subscription Plans, Account Management, Business Workspaces, AI Workforce, Business Brain, Mission Control, AI Autopilot, Lead Intelligence, Marketing, Advertising, Content Studio, Funnels, CRM, Communications, Sales Automation, Appointments, Finance, Integrations, Security, Privacy, Troubleshooting, Developer Documentation, Release Notes, System Status, Help Centre.
- **19 Public legal and trust documents (`Unresolved` — professional legal review required, Appendix §25):** Terms of Service, Privacy Policy, Cookie Policy, Acceptable Use Policy, AI Usage Policy, Automated Communication Policy, Financial Authorization Policy, Subscription and Billing Policy, Refund Policy, Service Credit Policy, Data Retention Policy, Data Processing Agreement, Security Overview, Responsible Disclosure Policy, Subprocessor List, Service Level Agreement, Marketplace Policy, Developer Terms, Accessibility Statement.
- **Draft public product overview (Appendix §23):** Preserved as **Proposed** vision copy only — not a claim of commercial availability.

## R0-E skills and plugin evaluation governance (`C9` — `Approved` process)

**Zero skills, plugins, connectors or MCP integrations are installed, connected, purchased, activated or configured during R0-D.** When **R0-E** is separately authorized, it must conduct and document a formal capability and availability evaluation following all **eight required steps**:

1. **Inventory** installed Antigravity skills and available plugins.
2. **Discover** relevant additional skills and MCP integrations.
3. **Verify** actual connection and access status for every candidate (never assume installed or connected).
4. **Evaluate** capability, overlap, security, licensing, cost, maintenance and suitability.
5. **Phase-map** the exact development phase in which each tool is needed.
6. **Classify** every item as `Required`, `Recommended`, `Optional`, `Not Needed` or `Under Evaluation`.
7. **Flag authorizations** — identify every tool requiring explicit owner authorization before installation, connection or use.
8. **Record decisions** — document the selected tools and evidence-based reasons for selection.

### Initial R0-E evaluation shortlist (`Under Evaluation` — availability, connection and approval **Unverified**)

Do **not** assume any item below is installed, connected, necessary or approved for use:

| Candidate tool / category | Intended evaluation scope | Status |
| --- | --- | --- |
| Figma | Design systems, UI design, prototyping and design-to-code | Under Evaluation |
| Mobbin | Interface research and UX patterns | Under Evaluation |
| Design DNA | Design-system research and consistency | Under Evaluation |
| Context7 | Current framework and library documentation | Under Evaluation |
| GitHub | Source control, pull requests and code review | Under Evaluation |
| Defense Factory | Security scanning and vulnerability workflows | Under Evaluation |
| Firecrawl | External research and documentation retrieval | Under Evaluation |
| Notion | Durable project knowledge and decision records | Under Evaluation |
| OpenSEO | SEO and competitive intelligence | Under Evaluation |
| Plugin Management | Plugin discovery and connection management | Under Evaluation |
| React / frontend best-practice and testing skills | Frontend architecture, accessibility and UI test guidance | Under Evaluation |
| PostgreSQL / database optimization skills | Schema design, indexing, locking and query optimization | Under Evaluation |
| AppDeploy, Railway and Render | Infrastructure and deployment evaluation for later approved phases | Under Evaluation |
| Native Antigravity capabilities and other discoverable skills | Built-in browser inspection, UI styling, generative UI, workflow orchestration and image generation (where applicable and separately authorized for cost/scope) | Under Evaluation |

Record completed R0-E evaluations, design decisions and prototype choices only after R0-E is explicitly authorized.
