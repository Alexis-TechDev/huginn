# Development roadmap

1. **Audit and recover.** The [Phase 1 audit](PHASE_1_EXISTING_SYSTEM_AUDIT.md) and [Phase 1B rehearsal](PHASE_1B_RECOVERY_REPORT.md) establish the Rails/Huginn and PostgreSQL baseline. Owner review is the next gate.
2. **Evaluate Sellbird separately after review.** Pin its version, check license and supported APIs, then exercise sandbox contracts with synthetic tenants and mock delivery.
3. **Extend workspace and adapter contracts.** Retain Rails authorization and PostgreSQL. Evaluate Node.js only against a measured orchestration need.
4. **Frontend compatibility and CRM.** Evaluate React, TypeScript and Tailwind alongside the recovered UI. Verify accessibility, both business pipelines and upstream Huginn navigation before replacement.
5. **Discovery and integrations.** Verify source rights, per-workspace capabilities, costs, retries and deduplication.
6. **AI workforce, Academy and RAG.** Preserve Ollama. Gate optional paid providers, document access, retrieval and agent certification independently.
7. **Communications and campaigns.** Reconcile external IDs, consent, approvals and human takeover before granting send authority.
8. **Security and resilience.** Exercise cross-tenant denial, abuse handling, recovery, stop controls and end-to-end tests.
9. **Owner-approved production release.** Agree monitoring, restore targets, rollback and operating costs before deployment.

## Multi-company administration

Phase 4B.2.3 consolidated multi-company administration and the persistent local workspace. Its independent review required five corrections. Phase 4B.2.4 addresses those findings and requires independent approval before Phase 4B.3A. Existing production release gates remain in effect.

| Phase | Verification checkpoint |
| --- | --- |
| 4B.2.4 | Notification and Telegram isolation, discovery write authorization, admin races, central AI grants and feed egress. Preserve Gates A and B. |
| 4B.3A | Company geographic profiles, onboarding, autocomplete, suggestions, geographic rules and location permission. |
| 4B.3B | Location evidence, validation, qualification, lead-level corrections and policy revision checks. Requires focused independent review before rollout. |
| 4B.3C | Discovery, geography and approval command centre. |
| 4C | Operator AI and geographic provider management, usage, budgets and renewals. |
| 4C.1 | Versioned packages, company subscriptions, entitlements, quotas and expiry. |
| 4C.2A | Invoices, adapter contract, webhook inbox, payment verification and settlement. |
| 4C.2B | Paystack and Flutterwave sandbox settlement. |
| 4C.2C | PayPal and Stripe sandbox settlement. |
| 4C.2D | Unified checkout, renewals, recurring billing, refunds, disputes, reconciliation and independent financial review. |
| 4D | Responsive operator and company UX, accessible onboarding, maps, analytics and commercial screens. |
| 5 | Private client integrations and company Sellbird. |
| 6 | Private AI Training Academy and scoped shared knowledge. |
| 7 | Company AI workforce and human-controlled tool access. |
| 8 | Comprehensive security, privacy, financial, load and recovery verification. |
| 9 | Explicitly authorized production release and separately approved live provider activation. |
