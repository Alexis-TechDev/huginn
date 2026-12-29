# DFS RevenueOS — R0-E Architecture Gap Audit

**Checkpoint:** R0-E Step 4 (persisting verified R0-E Step 3 read-only audit)
**Baseline audited:** `Alexis-TechDev/huginn`, branch `dfs-intelligence-v2`, `HEAD 1815785614230f29563a14bae35a8ac5877937b4` (13 unpublished commits)
**Classification:** **Verified Audit Record** (engineering baseline) + **`Working Baseline / Proposed`** transition architecture awaiting owner review. This document does **not** authorize R1 implementation, `R0-F`, `R0-G`, `R0-H`, or security remediation under `R0-SEC-F.2C-R2` (**`Unresolved / Blocked`**).
**References:** [docs/revenueos/README.md](../README.md), [IMPLEMENTATION_STATUS.md](../IMPLEMENTATION_STATUS.md), [DIVISION_CATALOGUE.md](../DIVISION_CATALOGUE.md), [FINANCIAL_ARCHITECTURE.md](../FINANCIAL_ARCHITECTURE.md), [DECISIONS_AND_BLOCKERS.md](../DECISIONS_AND_BLOCKERS.md).

---

## 1. Verified Stack & Codebase Snapshot

| Dimension | Verified State on Disk |
| --- | --- |
| Runtime & Backend | Ruby `4.0.10` (`mise.toml`, `Gemfile.lock`), Bundler `4.1.0`, Rails `8.1.4.1`, Puma `8.0.4`, Devise `5.0.4`, `delayed_job` + Huginn `rufus-scheduler` (`bin/threaded.rb`). |
| Database | PostgreSQL `18` (`pg 1.7.0`, PG-only migrations using `jsonb`, `plpgsql` triggers, composite FKs, `gen_random_uuid()`); `db/schema.rb` is gitignored (`.gitignore:31`). |
| Frontend | React `19.2.9`, TypeScript `5.9.3`, Tailwind CSS `4.3.5`, esbuild `^0.28.0`, Playwright `1.58.2`; 11 files in `frontend/` compiling to gitignored `public/dfs-v2/workspace.{js,css}`. |
| DFS Footprint | 91 total migrations (17 DFS creating **33 DFS tables**), 9 models (`app/models/lead_intelligence/`) + 22 inline AR models across 5 service namespaces, **25 DFS services** (`app/services/lead_intelligence/`), 8 DFS/Admin controllers, **6 custom Huginn agents** (of 80), 34 standalone Docker check scripts (`spec/*_check.rb`), 4 Playwright specs. |
| RevenueOS Product Code | **Zero.** No `CustomerAccount`, subscription/billing/ledger tables, AI workforce/Brain/Mission Control, luxury UI tokens, or separate Platform Admin portal exist yet. |

---

## 2. Preservation Plan (Reuse As-Is — `Approved` Direction)

- **Core Rails/PostgreSQL foundation:** Devise `User` identity (`app/models/user.rb`), `LeadIntelligence::{Lead,ConversationEntry,Reminder,AlertDelivery,GeographicPolicy,GeographicDecision}`, `WorkspaceLeads` row-locked optimistic-versioned CRM writes, `WorkspaceController` strict CSP & `Cache-Control: no-store`.
- **Security & isolation controls:** `CommunicationGateway` fail-closed `MockDelivery` boundary + stop/policy lock discipline, `CompanyTelegram` verified-bot/destination claim model, `IntegrationWebhook` pre-parse HMAC-SHA256 + 64 KB cap + AES-256-GCM sealing, `FeedScanner` DNS-pinning/SSRF guard, `AiManagement` append-only `Audit` (`readonly?`) + advisory-locked Ollama inference.
- **Bounded external adapters:** All 6 custom Huginn agents (`LeadDiscoveryAgent`, `LeadFollowUpAgent`, `CustomerSourceAgent`, `HackerNewsFreelanceAgent`, `NigeriaDevelopmentNoticeAgent`, `WorldBankPropertyAgent`) and hardened `ops/sellbird/` (`network_mode: none`, `read_only: true`, non-root).

---

## 3. Controlled Extension Plan (`Working Baseline / Proposed`)

- **`LeadIntelligence::Business` (`app/models/lead_intelligence/business.rb`):** Add nullable `customer_account_id` FK (backfill then enforce `NOT NULL`), relax `key` regex to support general tenant slugs alongside existing `devforge`/`properties`/`client_*` keys, and allow editing all workspaces via workspace admin rather than restricting edits to `client_profile?`.
- **`LeadIntelligence::Membership`:** Retain business roles (`owner`, `admin`, `member`) underneath new `AccountMembership` (account owner/admin/member + agency delegation).
- **`WorkspaceController` & `frontend/workspace.tsx`:** Extend with account context, Light/Dark/System theme switcher, RevenueOS luxury design tokens (see [DESIGN_SYSTEM_SPEC.md](DESIGN_SYSTEM_SPEC.md)), and staged migration of remaining legacy ERB sections (`Discovery`, `Approvals`, `Followups`).
- **`AiManagement`:** Evolve per-business `monthly_budget_microusd` caps into account-shared credit reservations backed by the financial ledger.

---

## 4. Structural Refactoring Plan (`Working Baseline / Proposed`)

| Area | Verified Debt in Code | Required Refactoring |
| --- | --- | --- |
| Hardcoded `devforge` / `properties` coupling | `Lead::BUSINESSES` / `Business::KEYS` restrictions and branching in `business.rb`, `lead_inbound_emails_controller.rb:4`, `customer_source_agent.rb:16`, `classifier.rb`, `outreach.rb:55`, `geographic_policy.rb:20-33`, `alerts.rb`, `admin/companies_controller.rb:64`, and `ops/sellbird/{compose.yml,relay.py}`. | Replace hardcoded business lists with DB-backed `CustomerAccount` + `Business` lookups; migrate `devforge` and `properties` into one ordinary owner `CustomerAccount` with zero ID/key breakage. |
| Legacy Huginn `user_id` ownership | Base Huginn `Agent`, `Event`, `Scenario`, `Service`, and `UserCredential` belong to `User` (`app/models/user.rb:35-40`), not `Business`. | Keep Huginn internals user-owned behind narrow service wrappers; bind business access via explicit grant tables (extending `ai_provider_grants`); never expose raw Huginn CRUD to customers or AI. |
| Multi-worker rate-limit bypass | `config/environments/production.rb:71` uses `:memory_store` while `config/puma.rb:33-35` defaults to 2 workers, breaking Rails 8 `rate_limit` across processes. | Replace `:memory_store` with a shared cache store (see ADR-01 below). |
| Test harness fragmentation | 162 RSpec files are 100% base Huginn; 34 DFS check scripts (`spec/*_check.rb`) are hardcoded to disposable host `dfs423-test-pg` and excluded from `.github/workflows/ci.yml`. | Consolidate DFS verification scripts into CI-runnable specs alongside RSpec and Playwright before R1 commercial pilots. |

---

## 5. Newly Discovered Stage 2 Blockers & Active Holds (`Unresolved / Blocked`)

### Active Stage 0 Holds (Preserved — Do Not Bypass)
- **`R0-SEC-F.2C-R2`:** **`Unresolved / Blocked`** (`omniauth 2.4.1`, `jwt 3.3.0`, open static/secret/infra findings, 6 unverified platforms, browser qualifications).
- **`R0-B`:** Independent unseen geographic admission holdout remains open.
- **`R0-C`:** `CommunicationGateway` lock inversion (`dispatch!` `Outbox -> Intent` FK at `communication_gateway.rb:177-180` vs. `revise!` `Intent -> Outbox` at `:117-146`) remains open and blocks live delivery.

### Newly Discovered Stage 2 Security & Tenancy Blockers
1. **Unaudited Admin Impersonation (`app/controllers/admin/users_controller.rb:84-101`):** `Admin::UsersController#switch_to_user` executes `bypass_sign_in(@user)` for any `User#admin?` with zero audit trail, zero reason, zero MFA/step-up, and zero customer consent — directly violating the audited-only support invariant in [PRODUCT_SPECIFICATION.md](../PRODUCT_SPECIFICATION.md). **Must be disabled/removed and replaced with an audited, time-bounded, MFA-gated `SupportAccessSession` in Stage 2.**
2. **Hardcoded Invitation Fallback & Optional Email Confirmation (`app/models/user.rb:6,8`):** `INVITATION_CODES = [ENV['INVITATION_CODE'] || 'try-huginn']` and opt-in `:confirmable` conflict with verified-email self-serve registration and trials. **Must be replaced in Stage 2.**
3. **Global CSP Disabled (`config/initializers/content_security_policy.rb:7-28`):** CSP is active only on `WorkspaceController` and `GeographicPoliciesController`; legacy and `/admin/*` routes have no CSP. **Must be hardened for `/platform_admin/*` and app-wide in Stage 2.**

---

## 6. Approved 5-Namespace Financial Consolidation (`R0-D` Finding `L3`)

The financial authorization scope is **`Approved`** ([FINANCIAL_ARCHITECTURE.md](../FINANCIAL_ARCHITECTURE.md)). To avoid fragmenting transactions across 11 microservices, all **11 Appendix §15 logical financial modules** plus **`Profitability Guard`** consolidate cleanly into **5 Rails service namespaces** under `app/services/revenue_os/finance/` sharing one PostgreSQL transaction boundary (`Working Baseline / Proposed` for R1 Stage 4):

| Consolidated Namespace | Mapped Appendix §15 Modules & Guards | Key Invariants Preserved |
| --- | --- | --- |
| `Finance::Billing` | Billing Engine, Payment Gateway, Platform Treasury | Methods A/B/C; hosted checkout only; Paystack & Flutterwave as `Candidate (Proposed)`; zero raw PAN/CVV/PIN/password/OTP storage. |
| `Finance::Entitlements` | Entitlement Engine | Server-side `EntitlementGuard` backed by `FeatureRegistry` + immutable `PlanVersion`; renewals never lift security suspensions. |
| `Finance::Ledger` | Financial Ledger, Reconciliation Engine | Append-only minor-unit accounting, linked adjustments, idempotency keys, webhook/statement reconciliation, uncertain-outcome holds. |
| `Finance::Governance` | Budget Engine, Spending Guard, Financial Approval Centre | `F0`–`F5` (**`F2` default** for new paid actions), independent of `A0`–`A5`, atomic reservations, lag buffers, FX/tax/fees, opt-in capped replenishment. |
| `Finance::Intelligence` | Finance Centre, Financial Intelligence, **`Profitability Guard`** | Observed provider/infra costs vs. revenue, margin tracking, customer profitability views, and variance alerts. |

---

## 7. Open Infrastructure ADRs Required Before R1 (`Unresolved / Blocked`)

Each item below must be formally decided before Stage 2–4 implementation begins:

| ADR | Decision Needed | Candidate Options (`Candidate (Proposed)` / `Unresolved`) | Blocking Stage |
| --- | --- | --- | --- |
| **ADR-01** | Shared cache & rate-limit store | Redis-compatible store vs. PostgreSQL-backed Solid Cache (resolves multi-worker `rate_limit` bypass). | Stage 2 |
| **ADR-02** | Private object storage | S3-compatible private bucket (MinIO / Cloudflare R2 / AWS S3) for encrypted uploads and exports. | Stage 2 / Stage 5 |
| **ADR-03** | PostgreSQL Row-Level Security (RLS) | Whether to layer RLS beneath Rails server-side tenant scoping and how background jobs set tenant context. | Stage 2 |
| **ADR-04** | Vector retrieval for Business Brain | `pgvector` inside PostgreSQL vs. separate retrieval store (dimensions, indexing, tenant isolation). | Stage 5 |
| **ADR-05** | Dedicated credential vault | OpenBao vs. managed secret store for customer integration credentials & key rotation. | Stage 3 / Stage 4 |
| **ADR-06** | Portable off-device backup key escrow | Replace single-machine Windows CurrentUser DPAPI (`%LOCALAPPDATA%\DFS-Recovery`) with portable off-device encrypted key recovery & tested restore before any operational DB migration. | Stage 0 / Stage 2 |
