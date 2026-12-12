# Phase 4B.2.2 legacy security and consistency

Reviewed baseline `1d8eeedcc99c131d78c8139e8a3fddf249ce75c8`. The independent review passed Gate A and the V2 portion of Gate B. It blocked Gate B on the legacy pipeline.

| Finding | Correction | Affected files |
| --- | --- | --- |
| High — A denied legacy stage drop reached generic error feedback and retained evidence, controls and draft text. | Discard the protected document on access loss, invalidate the request, and provide a fresh session or workspace link. Reauthorize restored pages through a GET. | `public/dfs-workspace.js`, `app/views/layouts/command_centre.html.erb`, `app/controllers/lead_intelligence_controller.rb` |
| Medium — Outreach authorized before locking and accepted stale editable state. | Share business, membership and scoped lead locks with legacy CRM writes. Version-check editable actions and advance the CRM version with each new conversation entry. | `app/controllers/lead_intelligence_controller.rb`, `app/views/lead_intelligence/_conversation.html.erb`, `app/services/lead_intelligence/outreach.rb`, `app/services/lead_intelligence/approved_email.rb` |
| Low — Pipeline totals were computed before the source filter. | Count from the final authorized, filtered relation before pagination, using the existing lane mappings. | `app/controllers/lead_intelligence_controller.rb` |

## Legacy request handling

Board drag-and-drop is the legacy CRM's asynchronous write. A 401 or session redirect discards the document and offers sign-in. A 403 or protected-operation 404 discards it and offers the independently authorized workspace entry point. A 409 triggers a fresh GET to reauthorize the board and the selected lead before retaining the draft. A failed authorization check discards the document. Validation and ordinary transport failures retain the current board and allow retry. Stage conflicts require a fresh board and explicit action.

Inspector links, workspace links, note, approval and conversation forms use document navigation. Rails authorizes them, and legacy CRM responses use `no-store`. Page exit clears the DOM and aborts pending stage requests. A restored document makes a fresh GET, including after a form response, where a lead detail URL is used. These controls apply to the active document and browser history. Previously viewed information can still exist in external copies.

## Conversation contracts

All browser actions require an active membership with management authority and scoped visibility at the locked lead. Assignment also requires the lead owner and an eligible target reviewer. Editable actions use the lead's current CRM version and return 409 on a stale token. The authorized edit conflict returns the submitted draft with the current record and version for explicit resubmission.

| Operations | Contract |
| --- | --- |
| `edit`, `reject`, `recommend` | Versioned draft editing. Lead update and activity entry commit together. Draft replacement invalidates prior approval. |
| `requirements`, `timeline`, `budget`, `preferred_contact_method`, `phone`, `email`, `consent`, `permit_email`, `handoff` | Versioned evidence, consent and handoff changes. Existing evidence and consent validation applies. |
| `assign`, `approval_required`, `return` | Versioned assignment or mode changes. `automated` remains disabled. |
| `inbound`, `revoke`, `stop`, `takeover`, `draft_only` | Fresh locked authorization. These actions record received evidence or impose a restriction, including opt-out and consent revocation. They can apply despite an unrelated version change. Duplicate inbound references retain their existing idempotency. |
| CRM approval and `send_email` | Version and exact reviewed draft or envelope are both required. The queue action records an existing approved intent and preserves the disabled external-delivery mode. |
| Authenticated provider inbound | Provider authentication, lead lock and message-reference deduplication. Browser version tokens do not participate. |

Browser mutations lock business → membership → lead. Existing outreach transactions then reuse the lead lock. Intent updates follow the lead lock. Queueing and approval do not acquire global stop or policy row locks while holding the lead. Gateway dispatch takes global stop → policy → lead and runs outside a caller transaction. The gateway still owns final stops, consent, suppression, takeover, outbox claims and dispatch.

## Initial verification

The original review observed a legacy HTTP 404 that left the inspector open and a nonmatching source that displayed lane totals with no cards. It identified the outreach authorization gap in the pre-lock controller path.

| Check | Result |
| --- | --- |
| TypeScript, Prettier, workspace build, JavaScript syntax and Git whitespace | Passed |
| Synthetic Chrome suite | 18 passed. The real Rails test was skipped in this run. |
| Final legacy-script Chrome rerun | Six passed. Covered 401, 403, 404, authorized 409, 422 and a delayed success after page exit. |
| Ruby syntax | The staged legacy controller and focused Rails runner parsed successfully. |
| Gate A — Current Rails/PostgreSQL concurrency regression | Unverified. The isolated Rails process timed out during framework initialization before the assertions ran. |
| Gate B — Real two-editor revocation | Unverified. The disposable sign-in endpoint returned an empty response while Puma preloaded Rails. The synthetic browser cases passed. |
| Conversation and communication integration checks | Unverified. The Rails startup blocker prevented completion of the pending-write, filtered-count and mock-only gateway runners. |

The two-editor regression uses `frontend/tests/workspace-rails.spec.ts` and `spec/phase4b1_browser_fixture.rb`. It exercises real Rails denials and deterministic browser drag events. `frontend/tests/legacy-workspace.spec.ts` checks response handling with synthetic browser requests. PostgreSQL assertions in `spec/phase4a_workspace_docker_check.rb` and `spec/phase4b21_pending_edit_check.rb` exercise scopes, stale writes and membership changes at a synchronized boundary.

Run the real browser check with the loopback Rails URL, disposable browser fixture credentials and `DFS_BROWSER_CONTAINER` set to the fixture's Rails container. The database mutation runs through a separate Rails process and is restricted to the disposable database and synthetic fixture account.

Physical pointer drag and browser-specific back/forward cache internals are outside the deterministic drag and history checks.

## Re-analyze write path

The previous Re-analyze path computed and persisted a draft from an unlocked lead with no expected version. A newer human draft or authorization change could occur before the write.

| Files | Correction |
| --- | --- |
| `app/views/lead_intelligence/_lead_detail.html.erb` and `app/controllers/lead_intelligence_controller.rb` | The form submits its observed CRM version and appears for the lead owner. Both short transactions lock business → membership → owned lead. The first authorizes input and version. The second rechecks both and returns HTTP 409 for a stale lead or 404 for lost visibility. Missing and malformed versions return 422. Assigned reviewers retain their existing CRM permissions and cannot Re-analyze another user's lead. An active member can still Re-analyze a lead they own. |
| `app/services/lead_intelligence/processor.rb` and `app/services/lead_intelligence/provider_analysis.rb` | Computation returns allowlisted analysis attributes outside both transactions. A configured local provider failure returns 503 after reauthorization and version validation. Rules-only analysis remains available where no local provider is configured. Original source columns and Facebook provenance are preserved. |
| `app/services/lead_intelligence/discovery.rb` | Newly created leads may receive optional local enrichment. The service captures the state at creation and compares it under the lead lock after computation. The comparison excludes notification bookkeeping and its timestamp so ordinary internal alert tracking does not disable enrichment. Enrichment preserves drafts under human control, stopped outreach, prior approval or existing conversation activity. Discovery retains its rules fallback. |
| `spec/phase4b22_reanalyze_check.rb` | The disposable PostgreSQL runner uses a mock provider and synchronization barriers for the HTTP and internal discovery paths. |

An authorized save advances the version and writes attributed analysis activity in the same transaction. An unchanged draft retains its approval. A replacement clears the legacy approval fields and lets the existing lead callback cancel pending communication intents and outbox entries. Human-controlled or stopped leads receive analysis metadata with their draft preserved. Analysis leaves consent and suppression state intact and schedules no delivery. Conflicting analysis results are discarded without replay.

The prepared regression checks cover authorized success, missing and malformed versions, a newer human edit and approval, two competing requests, membership revocation, an assigned reviewer's downgrade, a lead owner's active role downgrade, reassignment, cross-business denial, human takeover, provider failure, approval cancellation, source evidence, and a newer human-reviewed draft during internal discovery enrichment. The mock asserts that provider computation runs outside a database transaction.

## Final verification on 2026-12-12

Docker client and server reported version 29.10.1 through the normal approval process. PostgreSQL 18.7 accepted connections and returned `dfs1b_checks` as the current database. Migrations and Rails initialization passed in the new disposable environment. Puma served its sign-in route on a loopback-only port with no automation worker running. The 19 changed and untracked files from before final verification were archived and restored byte for byte in an ignored local backup.

| PostgreSQL runner | Passed assertions | Coverage |
| --- | ---: | --- |
| `phase4a_workspace_docker_check.rb` | 60 | Stale legacy and V2 writes, authorized conflict recovery, stage and follow-up preservation, atomic activity, CSRF and source-filtered legacy lane counts. |
| `phase4b21_pending_edit_check.rb` | 6 | Pending notes and conversation writes after revocation, role downgrade or reviewer reassignment. |
| `phase4b22_reanalyze_check.rb` | 14 | Version validation and races, approval preservation and cancellation, source provenance, human takeover, stopped outreach, provider failure and discovery enrichment. |
| `communication_gateway_docker_check.rb` | 30 | Exact approval envelope, consent, suppression, emergency stops, concurrent and interrupted claims, and mock-only send controls. |
| Gateway recovery with `COMM_RECOVER=true` | 3 | A committed claim stayed unreplayed after restart and reconciliation did not requeue it. |
| **Total** | **113** | All five invocations exited successfully. |

The Re-analyze runner's first invocation reached all 14 assertions then failed during fixture cleanup. Rails tried to null the required conversation lead ID. The runner now deletes only the synthetic conversation rows by explicit lead ID, and its full rerun passed.

All ten changed Ruby files passed syntax checks. TypeScript, Prettier, the production workspace build, JavaScript syntax and Git whitespace checks passed.

### Gate A — PASS

Rails and PostgreSQL verified that stale writes preserve the current stage, follow-up and attributed activity. An authorized legacy conflict retained the proposed note and returned a current version for explicit resubmission. Chrome exercised competing stage writes against Rails and verified one successful write and one conflict.

### Gate B — PASS

Chrome opened the same synthetic lead in the V2 profile and legacy inspector and entered an unsaved note in each editor. A separate Rails fixture process removed the user's DevForge membership. The legacy stage drop received a real HTTP 404 and the V2 note write received a real HTTP 403. Both editors discarded the protected evidence and draft controls. Returning to the legacy URL via browser history left the inspector, board and note field unavailable. Synthetic tests also verified that delayed responses cannot restore the protected view after it is discarded.

The final Chrome run passed all 19 tests with zero skips. It exercised one real Rails integration test and 18 synthetic browser tests. V2 stage movement passed with Playwright pointer-drag automation. The legacy denial exercised deterministic drag events with a browser `DataTransfer`; legacy pointer dragging and manual physical dragging were outside this run. The first Chrome run timed out launching the separate membership-revocation fixture. A longer test-only startup bound allowed the final run to complete.

## Reproducing the verification

Provision a fresh PostgreSQL and Rails pair with a loopback-only Rails port and a new disposable `dfs1b_checks` database. Use the current worktree files and compiled workspace assets. Leave automation workers off and leave original containers, volumes and recovery material alone. Check PostgreSQL readiness and database identity, migrate the disposable database, and start Rails. Seed the two synthetic businesses if the migration leaves them absent. Seed one synthetic user without a business membership before the communication gateway runner, which needs a separate user for its isolation assertion.

```sh
docker exec <postgres-test-container> pg_isready -U postgres -d dfs1b_checks
docker exec <postgres-test-container> psql -U postgres -d dfs1b_checks -Atc 'SELECT current_database()'
docker exec <rails-test-container> bundle exec rails db:migrate
docker exec <rails-test-container> bundle exec rails runner spec/phase4a_workspace_docker_check.rb
docker exec <rails-test-container> bundle exec rails runner spec/phase4b21_pending_edit_check.rb
docker exec <rails-test-container> bundle exec rails runner spec/phase4b22_reanalyze_check.rb
docker exec <rails-test-container> bundle exec rails runner spec/communication_gateway_docker_check.rb
docker exec -e COMM_RECOVER=true <rails-test-container> bundle exec rails runner spec/communication_gateway_docker_check.rb
npm run typecheck:workspace
npm run lint:workspace
npm run build:workspace
node --check public/dfs-workspace.js
npm run test:workspace -- --workers=1
```

For the browser invocation, seed the synthetic account with `spec/phase4b1_browser_fixture.rb` and set `DFS_BROWSER_URL`, `DFS_BROWSER_CONTAINER`, fixture credentials and the installed Chrome path. Run the real test with those settings to exercise two-editor revocation and the concurrent stage regression. Clean up the synthetic browser account with the same fixture script afterward.

Independent re-review and the production gates in [RELEASE_GATES.md](RELEASE_GATES.md) remain required.
