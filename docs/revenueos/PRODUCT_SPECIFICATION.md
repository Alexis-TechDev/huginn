# DFS RevenueOS master product specification

**R0-D reconciled specification — awaiting final owner review.** Reconciled against the Consolidated Master Blueprint v1.0 (21 December 2026 Reconciliation Supplement and 15 December 2026 Approved Strategic Blueprint Appendix). Strategic vision, hierarchy and engines are **Approved**; infrastructure candidates, operational personas and migration mechanics remain **Proposed** or **Unresolved** as marked below.

**Acquire Customers. Automate Sales. Grow Revenue.**

DFS RevenueOS is a multi-tenant, subscription-based SaaS AI-powered customer acquisition, marketing, sales, business automation and revenue growth platform operated by DFS DevForge. It targets entrepreneurs, businesses, agencies and enterprises across configurable local, national and international markets using an open-source-first, integration-friendly strategy. The existing DFS Lead Intelligence System (`Alexis-TechDev/huginn`, branch `dfs-intelligence-v2`) provides the Rails, PostgreSQL and Huginn engineering foundation. See the [documentation index](README.md) for classification definitions, source precedence and draft status.

## Five-block platform hierarchy (`Approved`)

Operational authority flows **Platform Administration → Customer Account → Business Workspace → AI Workforce**, supported by public-facing entry surfaces and shared platform infrastructure.

| Block | Scope, authority and responsibilities | Status |
| --- | --- | --- |
| 1. Public Platform | Marketing website, pricing, product documentation, help centre, developer documentation, public landing pages and system status. Must distinguish live, beta and future roadmap features. | Build scope **Approved**; creation deferred to separately authorized **R0-F**. Exact IA **Proposed** in [design brief](DESIGN_BRIEF.md). |
| 2. Platform Administration | Separate privileged portal (not a duplicate identity system). Manages **18 platform capabilities**: customers, businesses, subscriptions, feature registry, usage, providers, budgets, integrations, payments, promotions, security, health, support, rollouts, analytics, announcements, emergency controls, and profitability/reconciliation. **No unrestricted access to private customer content** — audited authorized support and aggregate reporting only. | **Approved** boundary; exact admin personas and grants **Unresolved**. |
| 3. Customer Accounts | Account settings, subscriptions, billing, payment methods, shared resource credits, team management and business workspace portfolio. Workspace data access follows explicit policy and authorized scope. | **Approved** hierarchy; migration mechanics and ownership transfer **Unresolved**. |
| 4. Business Workspaces | Independent business environments containing Business Brain, AI Mission Control, AI Workforce, Marketing, Advertising, Lead Intelligence, CRM, Sales, Communications, Customer Success, Finance and Revenue Intelligence. Supports delegated **agency and client access** (client users receive scoped access to their own workspace and agreed deliverables). | **Approved** scope; exact agency/staff/client delegation contracts **Unresolved**. |
| 5. Shared Platform Infrastructure | Ten shared services: (1) Identity and access control, (2) Tenant isolation, (3) AI orchestration, (4) Financial authorization, (5) Communication authorization, (6) Integration gateway, (7) Workflow automation, (8) Credential vault, (9) Audit engine, (10) Backup and recovery. | **Approved** architecture scope; concrete implementation candidates **Proposed / Unresolved**. |

**AI Workforce execution boundary (`Approved`):** An AI worker executes as an attributable principal within an assigned business, role, capability set, autonomy ceiling and budget. A supervisor’s orchestration never expands those grants.

## Technology authority and infrastructure candidates

- **Authoritative foundation (`Approved`):** Ruby on Rails and PostgreSQL remain authoritative (modular monolith initially); React, TypeScript and Tailwind CSS frontend; Devise unified human identity and session authority; Huginn scheduled discovery and collection under controlled capabilities; Sellbird isolated draft-only communication adapter. No competing authentication, CRM or financial authority, and no unnecessary microservices.
- **Infrastructure candidates requiring architecture review (`Proposed / Unresolved`):** Redis-compatible jobs and cache, private S3-compatible object storage, PostgreSQL row-level security (RLS), vector retrieval infrastructure, dedicated encrypted credential vault (e.g., OpenBao or managed alternative), and PWA packaging.
- Preserve existing user and CRM identities during migration into the customer account hierarchy. Keep work, memory and external credentials scoped to the business. Provider adapters return evidence and execute approved actions strictly through RevenueOS policy.

## Seven RevenueOS engines (`Approved`)

1. **Acquisition** — Organic, inbound and authorized paid demand generation.
2. **Discovery** — Permitted market, opportunity and prospect discovery with provenance.
3. **Capture** — Voluntary lead capture, forms, magnets and inbound qualification.
4. **Intelligence** — Business Brain, geographic, commercial and market intelligence.
5. **Engagement** — Consent-governed omnichannel communications, playbooks and nurture.
6. **Conversion** — Catalogue, appointments, proposals, contracts and human sales close.
7. **Optimization** — Experimentation, attribution, revenue analytics and supervised improvement.

AI coordinates missions across these engines within customer-approved geography, channel, budget, autonomy and reporting constraints.

## Existing-to-RevenueOS transition map (`Approved` preservation direction)

Reproduced from Consolidated Master Blueprint v1.0 Appendix §32 to anchor preservation of existing V2 work. Local implementation reality is tracked exclusively in [implementation status](IMPLEMENTATION_STATUS.md).

| Existing capability | RevenueOS destination |
| --- | --- |
| Huginn discovery | Lead Intelligence and Opportunity Radar |
| Existing Rails backend | Core RevenueOS application |
| PostgreSQL | Central platform database |
| React workspace | Business Workspace foundation |
| Geographic policies | Geographic Intelligence and Geographic Guard |
| Geographic assessment | Prospect qualification |
| AI provider management | AI Resource Management |
| Sellbird integration | Unified Communication Centre |
| Communication approval controls | Communication Guard |
| Consent and suppression | Privacy and communication governance |
| Existing recovery mechanisms | Backup and Recovery |
| Company profiles | Business Brain and workspace configuration |
| Customer sources | CRM and discovery intelligence |
| Workspace permissions | Tenant and Access Guards |

## Product outcomes and constraints

- Operate a repeatable [growth cycle](BUSINESS_GROWTH.md) across sectors, with sourced opportunities, contact permissions, explainable qualification and human handoff.
- Attribute outcomes to source and campaign with visible measurement limits. Use discovery and AI credits as resource allowances. Avoid sales or revenue guarantees.
- Preserve **DFS DevForge** and **Alexis Prime Properties** as ordinary customer business workspaces under the owner’s customer account (not hardcoded into platform administration), with independent markets, data and permissions.
- Apply delegated AI controls, spend and risk restrictions, stop controls, recovery and evidence verification across the [42 product divisions](DIVISION_CATALOGUE.md).
- Keep historical code, workflows and rollout gates traceable through the [implementation matrix](IMPLEMENTATION_STATUS.md) and [open decisions](DECISIONS_AND_BLOCKERS.md).
