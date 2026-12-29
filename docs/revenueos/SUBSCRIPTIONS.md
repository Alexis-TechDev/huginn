# Subscriptions and entitlements

## Working five-tier commercial baseline (subject to final confirmation — `C3`)

Under owner-approved decision **C3**, `Basic`, `Plus`, `Pro`, `Business` and `Enterprise` form the **working five-tier commercial baseline** (21 December 2026 Reconciliation Supplement). **These working prices and limits do NOT constitute final commercial approval.** Final feature matrices, role allocations, add-on pricing, unit metering, tax, refunds, grace durations and downgrade priorities require explicit owner confirmation before implementation or launch.

Prices are in NGN. Monthly AI and discovery allowances are shared account-wide across the customer account’s business workspaces. The human user cap includes the account owner. Business, user and storage limits apply across the account. **Included credits reset monthly even on annual subscriptions, with no rollover initially.**

| Plan | Monthly NGN | Annual NGN (proposed 15% discount) | Businesses | Human users | Monthly AI credits | Monthly discovery allowances | Storage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Basic | 35,000 | 357,000 | 1 | 1 | 5,000 | 150 | 500 MB |
| Plus | 85,000 | 867,000 | 3 | 3 | 15,000 | 500 | 2 GB |
| Pro | 180,000 | 1,836,000 | 7 | 10 | 40,000 | 1,500 | 5 GB |
| Business | 350,000 | 3,570,000 | 20 | 30 | 80,000 | 4,000 | 15 GB |
| Enterprise | From 750,000 | Negotiated | Custom | Custom | Custom | Custom | Custom |

- **Proposed annual discount:** **15%** (`1.8 months equivalent`; `12 × monthly × 0.85`). Enterprise annual terms are negotiated.
- **Trial baseline (`Proposed` working term):** Seven-day trial requiring verified email, one workspace, one human user, 300 AI credits and 30 discovery allowances. **Draft-only, no card required, and no permanent free plan initially.** External side effects require eligibility and activation independent of trial registration.
- **Superseded historical pricing (`Superseded`):** Do **not** reinstate earlier quotas or rename `Pro` to `Professional`. Earlier four-tier company-level drafts in [legacy commercial architecture](../COMMERCIAL_ARCHITECTURE.md), illustrative `Starter`/`Professional` packages (1/3/5/15 workspaces) in Master Blueprint Appendix §12, and the `Professional` label in [R0-A](../reports/REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) are retained strictly for provenance.

## Working feature and role allocations (`Proposed` / `Unresolved`)

Derived from earlier planning preserved in the 21 December 2026 Supplement. **Exact Basic/Plus role identities, feature ceilings and final tier matrix remain `Unresolved`.** **No plan grants unapproved live operations.**

| Plan | Working AI role count | Working capability allocation |
| --- | --- | --- |
| Basic | 7 AI roles (`Unresolved` exact list) | Entry account scope; exact feature ceilings require owner confirmation. |
| Plus | 16 AI roles (`Unresolved` exact list) | Expanded account scope; exact feature ceilings require owner confirmation. |
| Pro | All 28 standard AI roles | Advanced AI, Academy, Mission Control, supervised Autopilot, simulation, custom roles, discovery, CRM, engagement, catalogue, appointments, proposals/contracts, customer success, Content Studio (media credits), SEO, funnels, magnets, chatbot, domains, advertising, experiments, inbox, finance, revenue analytics, reports, export and limited API/webhooks. **Voice** is a paid add-on candidate. |
| Business | All 28 standard AI roles + agency scope | Adds agency operations, departments, advanced approvals, client access, cross-business coordination and advanced API capabilities. |
| Enterprise | Negotiated | Negotiated workspaces, users, AI capacity/models, workflows, integrations, white-label, SSO, infrastructure, retention, approvals, reporting, support, SLA and billing. |

## Revenue streams and add-on catalogue candidates

- **12 Revenue streams (`Proposed`, Appendix §13):** SaaS subscriptions, AI service credits, additional workspaces, additional team seats, communication credits, premium AI models, premium integrations, additional storage, Marketplace, white-label licensing, Enterprise contracts and professional services.
- **12 Add-on catalogue candidates (`Proposed`; prices and eligibility `Unverified`):** Extra workspaces/users, AI credits, discovery allowances, communications, storage, landing pages, integrations, premium AI, voice, white-label, missions and media.

## Dynamic platform administration controls (`Approved` direction)

Platform administration must dynamically control plans, features, roles, limits, activity costs, regional prices, discounts, trials, enterprise agreements, lifecycle, customer profitability, provider costs, revenue, gross margin, reconciliation and alerts with versioned audit history. **A newly developed feature must first be registered in the feature registry before an administrator can assign it to subscription plans** (Appendix §11).

## Entitlement lifecycle

- Version plan terms and capture the effective plan, currency, allowance period, features and amendments for each subscription. Resolve access server-side across account subscription, workspace scope, actor permissions, capability state and policy. Reserve usage atomically and support audited reversals (`Approved` design invariant).
- **Proposed rules (`Proposed`):** Proposed purchased-credit validity of **12 months** subject to applicable law; configurable grace periods; **expiry pauses paid automation**; **downgrade preserves data and restricts access rather than deleting it**; **opt-in capped replenishment only**. Included credits and purchased credits remain auditable independently. See [financial architecture](FINANCIAL_ARCHITECTURE.md).
- Model trial, pending, active, expired and suspended access, with support for an approved grace period. Verify renewal against the invoice and prior paid-through period. A renewal cannot lift a security suspension or replay old jobs.
- **Unresolved lifecycle parameters (`Unresolved`):** Exact grace durations, tax treatment, refund rules, **applicable-law review for the proposed 12-month purchased-credit validity**, credit and discovery unit metering definitions, consumption order, downgrade restriction priorities, proration, over-limit remediation and add-on prices remain open.

## Commercial economics (`Unverified`)

- **Target gross margin (`Unverified`):** **75–85%** (requires real provider, infrastructure and support cost validation).
- **Illustrative 20-customer scenario (`Unverified` — no forecast guarantee):** Annual revenue NGN `19,425,000`; operating expense NGN `11,400,000`; pre-tax operating profit NGN `8,025,000`; surplus after launch expense NGN `6,525,000`; estimated break-even `10 customers`. Customer mix, pricing, margins, credit economics and utilization are **Unverified** and require pilot validation.

Historical draft figures and additional policy decisions are recorded in [outstanding decisions](DECISIONS_AND_BLOCKERS.md).
