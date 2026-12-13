# Subscription, payment and reconciliation architecture

The commercial programme begins in Phase 4C.1. Rails and PostgreSQL own entitlements and settlement. A gateway verifies evidence of payment. The browser return route presents status from Rails.

## Subscriptions and entitlements

Version Starter, Professional, Enterprise and Enterprise Custom packages with snapshot pricing, currency, features, quotas and add-ons. Keep auditable trial, complimentary and transitional grants with authority and expiry. Model pending, trial, active, expired and suspended states with durable transition events. Settlement can extend a paid period without overriding a security suspension. Renewal starts from the later of eligible paid-through time and current time, using the authorized invoice period.

Require a Rails entitlement check at request acceptance, before queued execution and before persistence or delivery. Check feature access and quotas for geographic search, live location, discovery, inference, Academy, integrations, workforce and Sellbird. Use transactional quota reservations and idempotent usage adjustments. Preserve appropriately scoped data and security controls through expiration. Renewal restores eligible future access without replaying old jobs. Operators need exception, expiry and payment views. Company billing administrators need scoped plans, usage, invoices, renewal and receipts.

The proposed package defaults below are editable drafts pending commercial approval. Lead allocations are ceilings. Essential isolation, consent, geographic accuracy and privacy apply across packages.

| Draft package | Monthly / annual NGN | Monthly qualified leads | Monthly AI operations | Team members | AI roles | Academy storage | Saved targets |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Starter | 35,000 / 357,000 | 300 | 1,500 | 3 | 1 | 1 GB | 3 |
| Professional | 75,000 / 765,000 | 1,500 | 8,000 | 15 | 5 | 10 GB | 20 |
| Enterprise | 150,000 / 1,530,000 | 5,000 | 25,000 | 50 | 15 | 50 GB | 100 |
| Enterprise Custom | Negotiated | Configurable | Configurable | Configurable | Configurable | Configurable | Configurable |

Plan daily discovery for Starter, more frequent scheduling for Professional, and priority scheduling for Enterprise. Version geographic discovery, workforce, Academy, reporting, integration and Sellbird capacity separately so new capabilities can be activated only after verification.

## Gateway adapters and settlement

Use one adapter contract for checkout initiation, webhook authentication, payment verification, currency and method capabilities, recurring mandates, refunds, disputes and reconciliation. Implement Paystack and Flutterwave after the payment foundation, then PayPal and Stripe. Validate each gateway's merchant eligibility, currency, methods and recurring authority against official specifications at implementation. Sandbox and production configurations remain separate.

Adapter references include [Paystack payment verification](https://paystack.com/docs/payments/verify-payments/), [Flutterwave transaction verification](https://developer.flutterwave.com/docs/transaction-verification), [PayPal webhook integration](https://developer.paypal.com/api/rest/webhooks/rest/) and [Stripe webhooks](https://docs.stripe.com/webhooks).

Create an invoice and idempotent attempt before checkout. Transfer the minimum data. Authenticate the raw webhook before normalization and deduplicate durably by gateway, environment and event ID. Independently verify amount, currency, merchant, mode, company, invoice and attempt. Store monetary values in currency minor units. Verify network facts outside locks. To settle, lock company, subscription, invoice, attempt and verified transaction records in order. Unique settlement constraints prevent both replay and duplicate credit across gateways. Retain verification evidence when accounting needs operator reconciliation. Only verified settlement or explicit administrative entitlement may activate restricted services.

## Financial operations and reporting

Record renewals, proration, upgrades, downgrades and add-ons against versioned terms. Refunds and disputes use linked adjustment entries with provider verification and reconciliation. Recurring charges require consent and idempotent schedule and mandate handling. Ambiguous outcomes require review. Report outstanding invoices, recurring revenue and verified receipts by currency. Label estimated costs and margins. Track operator AI, geography and infrastructure costs separately from client subscriptions.

Verify invalid signatures, replay, merchant/invoice/amount/currency mismatches, concurrent duplicate settlement, recurring duplicates, early renewal, refunds and disputes, security suspension, expiry races and cross-company denials before activation. Rehearse migration, restoration and key recovery before any operational change.
