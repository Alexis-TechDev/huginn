# Product requirements

These requirements express the reconciled product direction (**Approved** direction; acceptance conditions describe future verification). The [implementation matrix](IMPLEMENTATION_STATUS.md) records present local evidence. See the [documentation index](README.md) for classification definitions.

## Cross-cutting product requirements (`Approved` direction)

| ID | Requirement | Acceptance condition |
| --- | --- | --- |
| PR-01 | Unified identity, explicit roles, customer account boundaries and business-scoped configuration. Preserve original users, memberships and records. | Two independent accounts and businesses exercise allowed and denied UI, API, background, export and delegated access. Revocation reaches queued work. A rehearsed migration preserves source links, IDs and history. |
| PR-02 | A versioned subscription, permissions and shared account allowance model controls enabled features, limits and expiry. | Requests, background execution and resulting writes recheck eligibility. Concurrent use cannot overbook allowances. Trial permits verified-email draft-only use within its caps. |
| PR-03 | Mission Control translates business objectives into a reviewed Growth Blueprint and campaigns. Business Brain and Academy provide approved knowledge and assessment records. | Users can preview effects, verify source citations, revoke knowledge access, roll back approved content versions and distinguish simulations from operating results. |
| PR-04 | Preserve permitted discovery, scheduled and manual scan, health/failure state, source attribution, deduplication, buying intent and geographic evidence. | Replay retains traceable attribution, blocks duplicates and honors current geography and source scope. Independently test false accepts and rejects. Qualification conveys its uncertainty and leaves consent decisions separate. |
| PR-05 | CRM records assignments, notes, stages, conversations, evidence, consent, appointments, source and outcomes with scoped visibility. | Authorized users can transition and resume records without losing history. Concurrent mutations use version checks. Other businesses and revoked users receive denials. |
| PR-06 | Communications support inbound and approved outbound, authorized channels, voluntary contact information, suppression, human approval and takeover. | Version-specific approval is enforced before dispatch. Stops, revocation and stale approvals veto queued work. Ambiguous delivery goes to reconciliation. Simulation remains isolated. |
| PR-07 | Campaigns coordinate organic and paid activity, funnels, lead magnets, approved content and experimentation. | A versioned campaign accounts for publication approval, audience permissions, spending ceilings and attribution. Pausing stops eligible future work. |
| PR-08 | Appointment, offer, proposal and customer-success journeys connect conversion and retention outcomes to the CRM. | Authorized availability, commitments, cancellations, and validated conversion and retention outcomes are traceable. Human approval gates sensitive terms. |
| PR-09 | AI agents operate with scoped tools, model and budget grants, auditable outputs and human escalation. | Untrusted sources cannot grant tools. Delegation cannot exceed policy. Operators can revoke execution authority and see why work paused. |
| PR-10 | Separate subscription settlement, service credit consumption and customer campaign spend. | Verified, replay-safe accounting supports adjustments, reconciliation and spending-limit enforcement under failures and concurrency. |
| PR-11 | Replaceable integrations expose scoped health and degraded states with controlled credential use, retries and reconciliation. | A disabled or revoked integration receives no new work. Duplicate callbacks and uncertain outcomes reconcile under native policy. A failed provider leaves domain records intact. |
| PR-12 | Dashboards present verified, estimated, simulated and unavailable metrics with provenance. Workspaces and administration support keyboard, mobile and theme preferences. | Users can read scope, currency, freshness and metric evidence. Key journeys handle empty, loading, failure and permission states at supported sizes. |
| PR-13 | Least privilege, retention, privacy, incident response and recoverability apply across all plans. | Approved reviews cover security, data lifecycle, provider rights, tenant isolation, restored data and protected key recovery. Production and external capabilities require explicit gates. |
| PR-14 | Agency, marketplace and developer extensions use delegated scopes and native authority. | Clients can revoke grants. Extension installations and APIs enforce same-scope entitlements and record versioned actions. |

## Security and financial governance engines (`Approved` architecture scope)

The 13 original security engines (Appendix §18) plus **`Profitability Guard`** (added by the 21 December 2026 Reconciliation Supplement as a financial governance requirement) form the 14 required governance engines:

| # | Engine | Responsibility |
| ---: | --- | --- |
| 1 | Identity Guard | Authentication, session protection, MFA and passkeys/step-up auth |
| 2 | Access Guard | Role-based backend authorization on every protected operation |
| 3 | Tenant Guard | Account and business-level isolation |
| 4 | Entitlement Guard | Subscription, feature registry and shared allowance enforcement |
| 5 | Geographic Guard | Geographic qualification and admission enforcement |
| 6 | Communication Guard | Authorized communication, consent, suppression, stops and takeover |
| 7 | Spending Guard | Deterministic financial authorization and ceiling enforcement |
| 8 | Credential Vault | Encrypted, scoped and revocable credential custody |
| 9 | AI Guard | AI tool least-privilege enforcement and prompt-injection defenses |
| 10 | Audit Engine | Traceable, tamper-evident operational and privileged-session history |
| 11 | Threat Intelligence | Centralized security monitoring, alerting and telemetry |
| 12 | Recovery Engine | Encrypted, protected and regularly tested backup and restoration |
| 13 | Privacy Engine | Data protection, consent records, retention and deletion governance |
| 14 | **Profitability Guard** | Platform-level financial governance monitoring provider costs, revenue, gross margin, customer profitability and variance alerts |

## Mandatory security controls, compliance targets and resilience

- **Mandatory security controls (`Approved` design requirements):** Separate privileged platform administration with **mandatory MFA**; customer MFA support, **passkeys/step-up authentication** for sensitive actions; backend enforcement on every protected operation; database constraints and RLS where approved; encrypted private object storage and credential vault; audited privileged sessions; WAF, rate limiting and secure transport; prompt-injection defense (external content treated as untrusted); scoped/revocable integration credentials; emergency shutdown controls at customer and platform level.
- **Target security and compliance frameworks (`Approved` design targets; posture `Unverified`; legal obligations `Unresolved`):** Design toward applicable requirements from OWASP ASVS, OWASP API Security, OWASP LLM security guidance, NIST Cybersecurity Framework, NIST AI Risk Management Framework, PCI DSS, the Nigeria Data Protection Act (NDPA) and GDPR where applicable. ISO 27001 and SOC 2 are future enterprise assurance objectives. **No formal compliance or certification claims may be made prior to independent verification.** Applicable NDPA, GDPR and PCI obligations require professional legal review.
- **Proposed resilience targets (`Proposed` / `Unverified`):** RPO **15 minutes**, RTO **4 hours**. These targets are unvalidated and require rehearsal and operational verification before launch commitments.

## Definition of done (`Proposed` — Appendix §28)

A module is not complete simply because its interface appears to work.

| Requirement | Completion condition |
| --- | --- |
| Functional implementation | Approved requirements satisfied |
| Authorization | Backend permissions verified |
| Tenant isolation | Cross-business access tests passed |
| Security | Relevant security controls verified |
| Financial integrity | Applicable accounting and concurrency tests passed |
| AI safety | Applicable adversarial tests passed |
| Regression | Existing capabilities remain functional |
| Documentation | Internal and public documentation updated |
| Accessibility | Relevant accessibility checks passed |
| Recovery | Recovery behavior verified where applicable |
| Independent review | Required review completed |
| Release readiness | Relevant release gates satisfied |

## Product success metrics (`Proposed` — Appendix §31)

Success is measured by verified commercial and safety outcomes, not feature count: (1) Qualified lead accuracy, (2) Customer acquisition rate, (3) Lead conversion rate, (4) Customer acquisition cost, (5) Attributed revenue, (6) Time saved, (7) AI operating cost, (8) Platform gross margin, (9) Customer retention, (10) Financial accuracy, (11) Unauthorized action rate, (12) Service availability, (13) Customer satisfaction.

The legacy [feature requirements](../FEATURE_REQUIREMENTS.md), [acceptance requirements](../TESTING_REQUIREMENTS.md) and phase specifications supply preserved implementation detail. Technical candidates — including Redis-compatible jobs and cache, private S3-compatible object storage, PostgreSQL RLS, vector retrieval/embeddings, dedicated credential vault, PWA packaging, provider activation and data retention periods — remain **Proposed / Unresolved** pending dedicated architecture review and verification.
