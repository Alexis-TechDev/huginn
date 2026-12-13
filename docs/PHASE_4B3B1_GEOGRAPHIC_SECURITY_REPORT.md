# Phase 4B.3B.1 Geographic Qualification Security Corrections

Published baseline `c69b671ba3c99bd791324547ee66613aec6895b3`.

| Finding | Correction |
| --- | --- |
| Exclusion precedence | Property qualification checks asserted purchase and property locations. Service qualification checks asserted service destination, delivery destination, business location and residence, with post location available as a fallback. All applicable claims are considered before choosing an inclusion. An applicable exclusion wins, and unresolved applicability requires review. |
| Remote delivery | Delivery scope can be disabled, limited to approved markets, worldwide, or limited to a separate country list. An explicit service or delivery destination must still qualify. Legacy consent grants remote delivery only within approved markets. The DevForge preset explicitly retains worldwide remote eligibility. |
| Evidence confidence | The decision records explicit claims, inferred metadata, unresolved or conflicting statements, and catalogue resolution. Catalogue recognition provides no independent corroboration of a source claim. Earlier generic verification labels are translated on read without modifying historical rows. |
| Reviewer integrity | An attributed decision records the source dimension, selected catalogue place, reason, timestamp, revision and lead version. Source evidence remains separate. A correction cannot negate a source exclusion or clear an unresolved one. Pre-existing unaudited corrections remain in the historical rows and are excluded from new assessments until reviewed again. |
| Place resolution | The resolver requires exact names or aliases with an optional recognized type, and every stated qualifier must be known, unambiguous and consistent with the hierarchy. An unqualified place with multiple catalogue interpretations can resolve to a shared ancestor only. |

There is no schema change or backfill. Remote scope and country selection live in the existing policy JSON and retain revision checks. The reviewer interpretation uses the existing decision record and actor relationship. Earlier decisions retain their original contents and may need explicit Re-analyze under the corrected rules. Changing geography grants no communication permission.

## Changed files

- Rails geography and audit. `geographic_assessment.rb`, `geographic_lookup.rb`, `geographic_policy.rb`, `geographic_decision.rb`, `geographic_policies_controller.rb`, and `lead_intelligence_controller.rb`.
- Presentation and log filtering. `_lead_detail.html.erb`, `filter_parameter_logging.rb`, `crm-request.ts`, `crm.tsx`, and `geographic-targeting.tsx`.
- Regression coverage. `phase4b3b_geographic_discovery_check.rb`, `geographic-rails.spec.ts`, and `workspace.spec.ts`.
- Documentation. `GEOGRAPHIC_INTELLIGENCE.md`, `PROJECT_PROGRESS.md`, and this report.

## Verification

Verification uses disposable PostgreSQL, synthetic source records and the local Chrome fixture.

| Check | Result |
| --- | --- |
| Geographic discovery and policy | 32 discovery and 20 policy checks passed. The new cases exercise multi-dimension exclusions, conflicting and unrecognized qualifiers, remote-only denial and country scope, claim provenance, and an attempted correction of an excluded original. |
| Gate A | 60 workspace and six pending-edit checks passed. |
| Gate B | 26 Chrome tests passed, zero failed and zero skipped. The suite includes real two-editor revocation, remote country settings against Rails, and distinct source and reviewer displays. Two selectors in the first run were corrected before the complete passing rerun. |
| Company authorization | Both company access and company profile suites passed. |
| Re-analyze and discovery | 16 Re-analyze and 10 linked discovery checks passed. The customer-source runner also passed with synthetic transports. |
| Communication | 30 mock gateway, three recovery and two PostgreSQL lock-order checks passed. |
| Source and assets | Ruby syntax, TypeScript, Prettier and workspace production build passed. |

Targeted screening of the changed files found only the existing synthetic coordinate pair used to test redaction. It found no credentials, private operational records, recovery paths or database exports. Git whitespace and connectivity checks passed.

The prior remote-only assertion expected a policy with no explicit remote consent to accept an international request. The replacement asserts denial for that configuration and separately proves authorized worldwide acceptance. The browser fixture now uses the explicit-claim status for a recognized source place. The prior reviewer assertion checked that an original row retained its evidence. The follow-up also checks that the new row keeps source evidence separate and unchanged, records an authorized reviewer and reason, and leaves approval and conversation state intact.

## Remaining review scope

Independent review should check exclusion applicability, the remote-country authorization boundary, qualifier ambiguity, and correction audit integrity. The limited offline catalogue supplies no independent verification of claims or exact administrative geometry. Production providers, production data and real-device behavior remain outside the rehearsal. The mock email gateway lock-order finding remains open before live email delivery. Phase 4B.3C remains deferred.
