# DFS RevenueOS · R0-B Geographic Admission Guard

17 December 2026 · **Conditional pass for independent engineering review**. Publication, production use and subsequent stages remain gated.

[Engineering baseline](REVENUEOS_R0A_ENGINEERING_BASELINE_REPORT.md) at `8d0d5e830713fc1eaa23a1174822c120070a6c02`. Implementation and synthetic checks at `20975d8a276bfe14a914250d38bc78af5ccd31cc` on `dfs-intelligence-v2`. Both follow the unmodified local 4B.3B.2 checkpoint `925db09ad9a29aaa4182238212fe8bb8568a6798`. No push.

## Reproduction and causes

The shared Rails Discovery.ingest path accepted all six reported patterns before the fix. Synthetic requests included an explicit buyer lead-in so commercial filtering could not hide a geographic failure. Every case created a record and invoked the test notification hook. The existing geographic runner was green at that same baseline.

The prior interpreter dropped unfamiliar word order when no claim matched. No separate inventory detected the missing evidence. A permissive service phrase could turn a reference location into a requested destination. Splitting a sentence before assessing conditions detached the remote predicate from its condition. Selection of one preferred destination and a check confined to remote qualification allowed a failed optional remote path to fall through to local acceptance.

| Case | Configured test | Before | After |
| --- | --- | --- | --- |
| A | Current residence after Abuja request, Nigeria selected and Ghana excluded | primary | excluded |
| B | Fronted present-time office statement, same policy | primary | excluded |
| C | Inverted residence, same policy | primary | excluded |
| D | Example studio, remote-only service restricted to Nigeria | remote | review, no qualifying country |
| E | Board condition across a conjunction, remote-only worldwide | remote | outside, no unconditional permission |
| F | Abuja service and required Ghana delivery, Nigeria selected and optional worldwide remote | primary | outside, delivery veto |

All six now returned `:irrelevant` at intake without a lead, associated draft or notification hook. The assessment retains distinct review, conflict, unknown, outside and exclusion reasons. An admission decision grants no permission to communicate or spend.

## Implementation and boundaries

All five implementation files are under `app/services/lead_intelligence/`.

- `conversation.rb` records truncation of title, body and supplied location before bounded text can conceal a destination. Offsets refer to sanitized text after HTML cleanup, whitespace normalization and coordinate removal. They are character positions within each field, not raw transport byte offsets.
- `geographic_interpretation.rb` attaches field and context positions, carries questions and conditions over coordinated clauses, and normalizes fronted complements and inverted subjects for parsing. Negative, historical, comparative, incidental, third-party and uncertain language cannot supply affirmative permission.
- `geographic_coverage.rb` independently enumerates deployment catalogue names and aliases in title and content, longest token phrase first, preserving source spans. It checks claim excerpts against the right field and occurrence. A remote claim cannot cover a place. Mixed incidental and destination contexts cannot exempt multiple locations. Uncovered places become unresolved evidence. Invalid spans, truncation or exceeded bounds require review. Location metadata is assessed separately with weaker provenance.
- `geographic_assessment.rb` uses commercial intent to select applicable dimensions. The existing offline lookup resolves affirmative candidates including administrative qualifiers. Unrelated service evidence, conflicts and unresolved applicable places cannot establish eligibility. Purchase and property locations govern property requests, so an overseas residence or travel alone does not disqualify a Rivers buyer. Service cases consider service, delivery, office and residence. Exclusions apply to original and effective claims. Both original and corrected mandatory destinations must qualify before remote evaluation. Disabled, approved markets, worldwide and country scope remain distinct. Admission requires primary, secondary or remote status.
- `discovery.rb` binds scan membership to the user and requested business, checks classification scope and rejects inconsistent feed, upstream and agent selections. Within the existing transaction it checks the accepted revision, current membership, account activity, business, source and full policy snapshot including settings. It retains locked duplicate checks, atomic lead and decision creation, post-transaction notification and renewed authorization before enrichment. The existing business membership boundary is authoritative. A future customer account hierarchy was not introduced.
- `spec/revenueos_geographic_admission_check.rb` is a separate Rails runner restricted to the disposable test database and host. It stubs enrichment and notification, checks actual intake against assessment, checks saved rows and hook calls, and validates evidence offsets. No historical suite was edited.

Original observations match by source, dimension, provenance and excerpt, then occurrence and stance, with a compatibility match for earlier evidence without offsets. New assessment time is separate. Existing attributed, revisioned reviewer decisions and per-dimension supersession remain in place. An unaudited historical correction still displays as review. Rejected discovery has no new persistent review queue. The assessment provides a safe reason and existing lead history remains available where applicable. No schema change, backfill or new provider.

## Executed verification

All data was synthetic. Rails runners used isolated PostgreSQL 18 on the internal Docker test network. The application and provider transports were controlled. These are local engineering results, not independent approval.

| Final decision matrix | Cases | Correct admissions | Correct rejections | Correct unresolved | False accepts | False rejects |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Six reported failures | 6 | 0 | 5 | 1 | 0 | 0 |
| Additional synthetic intake | 36 | 10 | 12 | 14 | 0 | 0 |
| Unchanged prior semantic evaluator | 25 | 7 | 10 | 8 | 0 | 0 |

Rejected includes excluded and outside. Unresolved includes review, conflicting and unknown. The 42 shared-intake cases and 25 evaluator cases have different scopes. Some cover similar language. The older nine failure categories below overlap regression coverage and are not added to matrix totals.

The first expanded 35-case run exposed two interpretation gaps and one new fixture expectation error. Fronted country names with a definite article and a legitimate buyer describing travel were corrected. For a missing purchase destination with an explicit exclusion the existing policy requires review instead of unknown. The new expectation was aligned before the final run. Both outcomes bar admission. Further checks covered punctuation variants, omitted claims, invalid offsets, mixed historical and delivery statements, multiple destinations, ambiguous aliases, unknown qualifiers, overseas buyers, unrelated requests and all remote modes.

[Previous nine cases](../PHASE_4B3B2_SEMANTIC_GEOGRAPHIC_SECURITY_REPORT.md) exercised in the current run:

| Case | Observed outcome |
| --- | --- |
| A | Excluded current residence vetoed the request. |
| B | Family reference supplied no property eligibility. Outside property denied and incompatible destinations conflicted. |
| C | Negative remote stayed outside. |
| D | Remote question stayed outside. |
| E | Comparison site supplied no eligible country, review required. |
| F | Negated destination stayed unknown. |
| G | Re-analysis preserved observation times and protected draft state. |
| H | Legacy unaudited qualification surfaced as review without rewriting history. |
| I | Cumulative corrections survived re-analysis and replacement superseded only its own dimension. |

### Regression log

| Check | Result |
| --- | --- |
| revenueos_geographic_admission_check | 47 passed including 42 intake decisions and five boundary checks |
| phase4b3b_geographic_discovery_check | 51 passed including the 25-case semantic matrix as one assertion |
| phase4b3a_geographic_policy_check | 20 passed |
| phase4b22_reanalyze_check | 16 passed including protected drafts, provider failure, stale enrichment and revoked access |
| lead_discovery_docker_check | 10 passed with sample feed and simulated provider failure |
| customer_source_docker_check | Passed including replay, scope, health, owned Page fixtures and simulated fetch failure |
| company_access_docker_check and company_profiles_docker_check | Both passed, including synthetic Atom and deactivation |
| phase4a_workspace_docker_check and phase4b21_pending_edit_check | 60 and 6 passed |
| communication_gateway_docker_check | 30 mock checks passed and 3 recovery checks in a second process passed |
| phase4b242_lock_order_check | 2 PostgreSQL stop-order checks passed |
| Workspace Playwright | 26 passed in Chrome including mobile, keyboard, 390/768/1440 px, navigation, expired sessions and geographic editing |
| npm run typecheck:workspace, lint:workspace, build:workspace | TypeScript, Prettier and minified esbuild/Tailwind output passed |
| ruby -c, git diff --check | All six Ruby files passed syntax and staged diff checks |

No reported skips. The broader pass ran during implementation. The final coverage edits were followed by syntax, admission, geographic discovery and re-analysis reruns. Expected mocked HTTP 503 and fixture I/O errors exercised failure handling. Existing locked frontend dependencies were reused. No live API result is implied. The three disposable containers were returned to stopped state.

### Security and concurrency

Independent PostgreSQL sessions raced identical requests and yielded one creation, one duplicate, one decision and one notification hook. Disabling the feed while assessment was in flight prevented insertion and notification. Altered same-revision settings failed closed. Additional checks covered omitted evidence, invalid offsets and an attempted correction of mandatory foreign delivery. Existing tests exercised stale revisions, revoked membership, business deactivation, cross-company feed denial, stale edits, re-analysis and protected approvals. No communication, policy, membership or billing authority was added.

Reviewed scoped changes and checked added lines with local redacted credential patterns. Gitleaks and OSV-Scanner were unavailable on PATH. This was not a full secret or dependency audit. Generated assets, Docker logs, test evidence containing private data and environment files are excluded from the checkpoints.

## Review gates

- The separate independent holdout was unavailable locally. The new cases were authored during implementation. Independent reviewers should supply unseen cases with mixed time, conditional and third-party references, repeated mentions, Unicode, qualifiers, truncation, reviewer conflicts and simultaneous changes of authorization. Check legitimate acceptance as well as denial.
- Coverage is bounded by the deployment catalogue and deterministic English interpretation. It cannot guarantee recognition of unknown names in arbitrary prose or identify text already omitted upstream. Multi-place incidental clauses may conservatively require review. No live geography, AI or transport was used.
- The [mock gateway claim versus revision lock inversion](../PHASE_4B24_SECURITY_REPORT.md#open-finding--mock-only-gateway-claim-versus-intent-revision) remains unresolved. Passing stop-order tests do not cover that interleaving. Keep live delivery blocked. R0-C requires separate approval.
- No operational database check or migration, frontend redesign, Sellbird change, commercial implementation or deployment. Stop here pending independent engineering review and owner authorization.
