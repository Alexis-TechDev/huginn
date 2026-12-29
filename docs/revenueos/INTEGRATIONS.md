# Integration strategy

RevenueOS owns identity, permissions, entitlements, mission and workflow state, leads, consent, drafts, approvals, ledger and reconciliation. Providers supply replaceable capabilities. Native CRM, budgets, auditing, human takeover and source attribution apply to every provider. Legacy [integration requirements](../PLUGIN_INTEGRATIONS.md) supply the preserved capability registry and activation rules.

**Classification legend:** **Existing** describes bounded local code or prior isolated evidence (not live production approval). **Candidate (Proposed)** means a named provider listed for consideration — **not** activated, configured, licensed, or approved for runtime use. **Proposed / Under evaluation** covers capability categories from Master Blueprint Appendix §21 and inherited provider options pending evaluation. **Deferred** puts an option outside current scope. **Not approved** denotes a use or change for which required authority is absent.

**Count reconciliation (`C7`):** **Individual provider entries** are separated from **capability categories** below and are not summed as equivalent counts: **4** existing bounded integrations (Table A), **14** named individual provider candidates including both **Paystack** and **Flutterwave** under **`C5`** (Table B), **9** additional capability categories from Appendix §21 (Table C), plus inherited grouped evaluations, deferred options and non-approved actions (Table D). **No payment provider, credential or live integration is activated or configured in R0-D.**

## Table A — Existing bounded integrations (4 providers)

| Provider | Classification | Intended responsibility and ownership | Dependency or evidence gap (`Unverified` for live use) |
| --- | --- | --- | --- |
| Huginn | Existing | Schedule and collect permitted events. Rails owns write admission and CRM. | Generic Huginn tooling needs separate capability and egress review before AI access. |
| Sellbird | Existing | Pinned isolated draft service and experimental draft adapter. Rails retains approvals, sends and CRM. | No operational service bridge. Review distribution duties (AGPL), image findings, credential boundary and confinement. |
| Ollama | Existing | Local inference with authorized grants and deterministic fallback. | Local evidence only. Provider selection, capacity, model rights and operational suitability need review. |
| Telegram | Existing | Isolated company internal notifications with a dedicated verified destination. | Controlled evidence only. Live verification and sending require explicit approval. |

## Table B — Named individual provider candidates (14 providers — `Candidate (Proposed)`, runtime `Unverified`)

| Provider | Classification | Intended responsibility and ownership | Dependency or evidence gap |
| --- | --- | --- | --- |
| n8n | Candidate (Proposed) | Bounded external automation through an allowlisted adapter. RevenueOS owns state and dispatch rules. | Avoid dual scheduling and duplicate side effects. Deployment and license review pending. |
| GrapesJS | Candidate (Proposed) | Page editing for Funnel Builder. RevenueOS stores versions and authorizes publishing. | Review template and asset handling, rendered accessibility and output sanitization. |
| Cal.com | Candidate (Proposed) | Availability and appointment adapter. RevenueOS owns consent and CRM links. | Verify scoped access, duplicate and canceled bookings, time zones and provider failure. |
| Chatwoot | Candidate (Proposed) | Inbox and handoff bridge. Native CRM records consent, control and conversation identity. | Verify data synchronization, support access, retention and send-denial behavior. |
| Mautic | Candidate (Proposed) | Campaign and lifecycle connector with native approval and suppression. | Check suppression synchronization, channel permissions and duplicate automation. |
| Formbricks | Candidate (Proposed) | Forms or feedback collection with purpose-scoped consent evidence. | Verify data minimization, tenant boundaries and deletion. |
| Matomo | Candidate (Proposed) | Web and funnel analytics. RevenueOS defines metrics and attribution. | Verify consent configuration, identifiers, retention and data ownership. |
| Metabase | Candidate (Proposed) | Governed reporting over approved data models. RevenueOS owns metric authority. | Verify embedding access, row isolation and aggregate leakage controls. |
| OpenStreetMap | Candidate (Proposed) | Map or place data boundary. Rails owns targeting and admission policy. | Confirm data, attribution, hosting and usage rules. The current catalogue is offline and separate (19 places). |
| ImageMagick | Candidate (Proposed) | Controlled image processing for approved workspace assets. | Validate parser isolation, supported formats, resource quotas and applicable licenses. |
| FFmpeg | Candidate (Proposed) | Controlled audio and video processing. | Verify codec choices, licensing, parser isolation and processing limits. |
| Paystack | Candidate (Proposed) (`C5`) | Candidate provider-tokenized payments and hosted checkout under verified settlement. | Candidate only — **not activated or configured**. Verify merchant eligibility, sandbox, methods and recurring mandates before activation. |
| Flutterwave | Candidate (Proposed) (`C5`) | Candidate provider-tokenized payments and hosted checkout under verified settlement. | Candidate only — **not activated or configured**. Aligns with 21 December 2026 Supplement; verify merchant eligibility, currency, methods and reconciliation before activation. |
| Apollo | Candidate (Proposed) | Proposed prospecting or enrichment candidate with original source attribution (no assumed consent for cold outreach). | Candidate only — **not approved, activated or configured**. Review permitted data use, credits, consent, API scope and accuracy. Contact reveals, exports and outreach require separate authorization. |

## Table C — Additional integration capability categories (9 categories — `Proposed / Under evaluation`, `C7`)

Added from Consolidated Master Blueprint v1.0 Appendix §21 as capability categories rather than approved providers:

| # | Capability category | Appendix §21 candidate options | Status | Evaluation requirement |
| ---: | --- | --- | --- | --- |
| 1 | Media generation | Approved AI media providers | Proposed / Under evaluation | Rights, content policy, per-asset credit cost and approval workflow |
| 2 | Social publishing | Authorized social platform APIs | Proposed / Under evaluation | Official API compliance, OAuth scoping, no platform evasion and publishing approvals |
| 3 | Advertising | Meta, Google, TikTok and other supported advertising APIs | Proposed / Under evaluation | Direct customer-owned ad accounts, billing verification, spend ceilings and lag-buffer reconciliation |
| 4 | Voice communication | Approved telephony providers | Proposed / Under evaluation | Call consent, recording notices, human transfer, retention and separate voice release gate |
| 5 | Electronic signatures | Approved signature providers | Proposed / Under evaluation | Legal validity, audit trail, webhook verification and scoped document storage |
| 6 | Secrets management | OpenBao or managed alternatives | Proposed / Under evaluation | Encryption, key custody/recovery, rotation, access auditing and deployment footprint |
| 7 | Security monitoring | Wazuh and suitable alternatives | Proposed / Under evaluation | Telemetry coverage, alert routing, data residency and operational maintenance cost |
| 8 | Infrastructure monitoring | Prometheus and Grafana | Proposed / Under evaluation | Metrics retention, access control, resource overhead and alerting integration |
| 9 | Application monitoring | Sentry or suitable alternatives | Proposed / Under evaluation | PII scrubbing, error redaction, hosting model and licensing/cost review |

## Table D — Inherited evaluations, deferred options and non-approved actions

| Option / scope | Classification | Intended responsibility and ownership | Dependency or evidence gap |
| --- | --- | --- | --- |
| Stripe and PayPal (`C5`) | Under evaluation | Potential international settlement adapter candidates. | Confirm sequencing after Paystack/Flutterwave evaluation, regional availability, merchant policy and fees. |
| OpenAI and Anthropic | Under evaluation | Mock provider contracts for approved AI tasks. | Runtime API, credentials, costs and activation unverified. |
| Gmail, Outlook, owned social surfaces, Firecrawl and OpenSEO | Under evaluation | Scoped mailbox or source adapters and public market or SEO research as permitted. | Fixture mailbox reads and historical owned-page cases have limited scope. Verify account rights, privacy, costs and live behavior independently. |
| Supabase transition and alternate hosted identity | Deferred | Possible infrastructure evaluation if requirements justify it. | Preserve unified Rails authentication and PostgreSQL authority. |
| Unrestricted AI access to tools, live Sellbird sending or unreviewed paid calls | Not approved | No delegated provider capability for these actions. | Keep native policy boundaries and live release gates. |

## Adoption gates (`Approved`)

For each adoption, record the owner, license review, provisioning and commercial status, account entitlement, data handling, cost, capability, version, health checks and rollback. Verify failure, revocation, replay and reconciliation with a test contract before operational use. A development connector or listed provider does not imply runtime access, license clearance or commercial suitability.
