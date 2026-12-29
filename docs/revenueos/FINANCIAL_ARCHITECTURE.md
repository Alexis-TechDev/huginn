# Financial architecture

## Approved hybrid funding model (`Approved` — Appendix §14 & Supplement)

| Method | Application | Boundary |
| --- | --- | --- |
| Method A — Direct provider billing | Advertising and supported third-party services | Customer-owned advertising accounts preferred. |
| Method B — Tokenized payment methods | Subscriptions and authorized replenishment/purchases | Hosted checkout; provider-tokenized only. |
| Method C — Prepaid service credits | AI processing and platform/resold services | Nontransferable service credits — **not** a general-purpose banking wallet or fund-holding transfer account. |

Subscription billing, AI service credits and campaign budgets remain strictly separate.

## Financial domains and 11 financial management modules (`Approved` financial authorization scope; detailed module decomposition `Proposed` — Appendix §15)

| Domain | Authority and lifecycle |
| --- | --- |
| Subscription billing | Versioned terms and invoices in Rails and PostgreSQL. A payment provider tokenizes payment details and processes authorized charges. The application verifies merchant, environment, account, amount, currency, invoice and attempt before recording settlement. |
| Service credits | An account-scoped balance and audited usage events measure service entitlements. Reservations, capture, release and adjustments use idempotent references. Credits represent platform service units with no general-purpose banking, withdrawal or transfer function. |
| Business and campaign budgets | Owners approve limits by business, campaign, provider, currency and period as applicable. Customers own advertising accounts. Record commitments and actuals from verified spend evidence and reconcile differences. Budget entries govern authorization and reporting. |
| Platform operations | Track infrastructure, model and acquisition costs separately from customer account balances and media spend. Profitability reporting uses observed costs and explicitly marked estimates. |

The **financial authorization scope** is `Approved`; the detailed **11-module decomposition** below (Appendix §15) remains **`Proposed` subject to Stage 1 repository validation**: (1) **Billing Engine**, (2) **Entitlement Engine**, (3) **Finance Centre**, (4) **Budget Engine**, (5) **Spending Guard**, (6) **Financial Approval Centre**, (7) **Financial Ledger**, (8) **Platform Treasury**, (9) **Payment Gateway**, (10) **Financial Intelligence**, and (11) **Reconciliation Engine**. In addition, **`Profitability Guard`** (added by the 21 December 2026 Supplement alongside the 13 security engines in [product requirements](PRODUCT_REQUIREMENTS.md)) governs platform margin, provider cost tracking, customer profitability and variance alerts.

## Controls, payment security and settlement (`Approved` invariants)

- **Payment security (`Approved`):** Use hosted checkout only. **Zero storage of raw PAN/card numbers, CVVs, PINs, banking passwords or OTPs.** **AI workers never receive payment tokens.**
- Operations use server-authoritative amounts in currency minor units. Keep domain, currency, owner, period, actor and policy version traceable. Linked adjustment entries preserve prior history. **Approved accounting treatment and retention remain `Unresolved`.**
- Use invoice and payment-attempt idempotency, authenticated verified provider events and durable reconciliation. Concurrent or repeated notifications yield one settlement. Provider results with uncertain outcome enter review before any retry, release or paid-period extension.
- **Deterministic spending controls:** Enforce account, business, campaign, provider, transaction and period-specific limits in the backend. Include **provider lag buffers, FX, tax and fees**, and emergency stops. Reserve before invoking a cost-incurring action. Revalidate grant, allowance, ceiling and approvals at execution. Record actual usage, reconcile reservations and hold uncertain or over-cap cases for human review. **No AI worker can independently increase authorized spending limits or initiate transfers.**
- Authorized replenishment requires explicit opt-in capped mandate, amount, beneficiary or budget, thresholds and stop conditions. Provider-held token references and recurring permissions are scoped and revocable. Changes to amount, funding authority or mandate require human approval.
- Reports present verified receipts, invoices, refunds and disputes, active commitments and actuals, credit reservations and costs, and estimates with their assumptions. Reconcile provider statements against internal entries and escalate variance, replay and unresolved disputes.

## Canonical financial autonomy (`F0`–`F5` — `C4`)

Under owner-approved decision **C4**, the table below adopts Appendix §16’s canonical working definitions for `F0`–`F5` while preserving preliminary R0-D safeguards. **F2 is the confirmed default for new paid actions (`Approved`).** Financial and communication guards remain independent of `A0`–`A5` in [AI workforce](AI_WORKFORCE.md), and the more restrictive rule across both scales applies. Exact operational thresholds remain **Unresolved**.

| Level | Canonical working authority (`C4`) | Preserved operational safeguard and gate |
| --- | --- | --- |
| F0 | No spending | Disabled or simulation only. No actual charge, reservation or spending commitment. |
| F1 | Financial recommendations only | Read-only scoped evidence (costs, balances and variances). |
| F2 | Manual approval for new paid actions **(default)** | Draft budgets, adjustments or replenishment requests require qualified human approval before commitment. |
| F3 | Execute within approved campaign budgets | Idempotent accounting, reservations and reconciliation inside existing limits; exceptions escalated. |
| F4 | Optimize approved budget allocations | Verified provider, valid mandate, policy, thresholds and applicable approval; no independent ceiling increases. |
| F5 | Manage explicitly authorized recurring financial operations | All underlying gates retained; escalate any change to authority, limits or mandates. |

Retain the [legacy settlement contract](../COMMERCIAL_ARCHITECTURE.md) for adapter and verification requirements (its historic four-tier package prices are **Superseded**). **Confirm exact approval thresholds, replenishment mandates, currency conversion/FX, tax, refunds, dispute handling, accounting treatment, retention periods and provider configuration (`Unresolved`) before implementation or activation.**
