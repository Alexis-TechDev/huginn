# Phase 4B.2.1 CRM integrity and security hardening

Reviewed baseline `d74d45b20d86a76897e0be4d4a55a5a982960371` on `dfs-intelligence-v2`. Phase 4B.3 requires independent review approval.

| Astra finding | Resolution |
| --- | --- |
| High · Stale legacy writes overwrite V2 changes | Both CRM write endpoints require the same microsecond UTC `updated_at` token. Legacy forms, approval and board drops send it. A stale edit returns 409. Authorized legacy recovery renders the current record and restores the submitted note. The note branch writes only a note and its version, including when older callers include stage or follow-up fields. |
| High · Protected profile remains after access denial | Read and mutation responses share one failure handler. A 401 clears the workspace and opens session recovery. A 403 drops CRM state, cancels requests, and revalidates the workspace before offering a lead-list link. A 404 removes the profile and offers a separately authorized list request. On 409 the profile stays disabled until a fresh authorized read succeeds. Drafts are discarded on denial. Mutations require a deliberate resubmission. |
| Medium · Legacy authorization timing | Both transactions lock active business, current membership and the lead in that order. The locked membership supplies the role and the lead query checks ownership or matching reviewer assignment. An admin role alone grants no access to another owner's leads. |
| Medium · Adjacent forms lose drafts | Profiles remain mounted by workspace and lead identity across version changes. A successful save resets its own form. An updated follow-up is shown alongside a conflicting local draft. Conflict recovery displays fresh values before a user can resubmit. |
| Medium · Invalid timestamps normalize | Explicit-offset inputs require Gregorian years 0001 through 9999, valid calendar dates, hours 00–23, and minutes and seconds 00–59. Offsets range from −14:00 to +14:00, with −00:00 rejected as an unknown offset. The resulting UTC year must also fit. Legacy local scheduling uses the server's configured zone and rejects skipped and repeated times. The browser rejects those times in its own zone before sending UTC. A clear operation uses an empty legacy input or JSON null. |
| Low · Pipeline totals include archived leads | Board totals sum the seven lane counts. Legacy aliases count in their mapped lanes. Lead Management still includes archived rows in the unfiltered search. |
| Low · Source location omitted | Show `lead.location` first as the recorded location and label a distinct `analysis_details.location` as inferred. New discovery writes populate the recorded field only from the source. Historical records may contain the old fallback, so the profile does not claim new provenance for them. |

## Version and activity boundaries

Legacy stage and follow-up edits, stage drops, notes and manual draft approval, plus V2 stage, follow-up and note changes, participate in the expected-version check. Successful changes advance the token by at least one database microsecond and commit activity in the same transaction. Failed validation, stale tokens and lost access create no success entry. Review notes remain mutable operational history. Independently durable, access-controlled audit evidence is a production gate.

Discovery creation and enrichment and processor analysis use normal Rails timestamped writes for evidence, qualification and draft fields. Outreach and mailbox intake update reviewer, consent or draft fields under lead locks with standard timestamps. Alert writes also use normal timestamps. The follow-up agent reads scheduling fields and rechecks them under a lead lock before recording a reminder delivery. These paths have no CRM client-token contract. Direct SQL and bulk writes can bypass timestamp updates and are outside the verified scope. There is no schema migration.

Lead list and board queries project only the columns required by the summary. Filters and list pagination survive a round trip to a profile within the same workspace. Mobile filters use a compact grid, cards show the received timestamp, and both note editors count UTF-8 bytes against the 4,000-byte server limit.

## Verification

- Gate A passed in PostgreSQL and Chrome. The legacy submission returned 409, preserved the newer stage and follow-up, appended no activity, and restored the authorized draft. A successful narrow legacy note made the previous V2 token stale. Competing legacy and V2 stage writes yielded one 200, one 409, and one stage activity entry.
- Gate B passed in Chrome. A real Rails 403 removed protected evidence and editing controls. A fresh authorized visit opened an empty editor. A separate delayed-response test delivered an obsolete profile response after access denial and confirmed that it could not restore evidence or drafts. The browser suite also exercised 401, 404 and authorized 409 recovery.
- `spec/phase4b21_pending_edit_check.rb` uses a barrier after legacy preflight to test membership removal, role downgrade and reassignment on a separate database connection. Each case returns 404 and leaves activity empty.
- `npm run typecheck:workspace`, `npm run lint:workspace`, `npm run build:workspace`, `node --check public/dfs-workspace.js` and `git diff --check` passed.
- `bundle exec rails runner spec/phase4a_workspace_docker_check.rb` passed 53 assertion groups on disposable PostgreSQL 18. It covered CSRF, forged tenant and record identifiers, calendar and offset validation, multilingual note limits, board counts, and location and evidence for both businesses. The focused pending-edit runner passed all three cases.
- `npm run test:workspace` passed all 13 Chrome cases, including 12 synthetic cases and one real Rails-to-Chrome journey. The journey also covered separate form drafts, workspace switching, touch-width layout, keyboard and drag-and-drop stage changes, and sign-out.
- The existing mock-only `spec/communication_gateway_docker_check.rb` and its separate `COMM_RECOVER=true` run passed 33 groups, including rejection of an outdated envelope and acceptance of an exact human approval. The first run needed a second synthetic user, which was added to the disposable database before the successful run.
- The Astra review supplied the baseline findings. The verification here used local synthetic fixtures. Independent review of this patch remains pending.

Chrome screenshots from the real Rails journey show the [desktop pipeline](phase4b21-screenshots/pipeline-1440.png), [tablet lead list](phase4b21-screenshots/leads-768.png) and [mobile lead list](phase4b21-screenshots/leads-390.png).

## Changed files

- Rails · `app/controllers/lead_intelligence_controller.rb`, `app/controllers/workspace_leads_controller.rb`, `app/models/lead_intelligence/lead.rb`, `app/services/lead_intelligence/crm_followup.rb`, `app/services/lead_intelligence/discovery.rb`, `app/services/lead_intelligence/workspace_leads.rb`, `app/views/lead_intelligence/_lead_detail.html.erb`, `app/views/lead_intelligence/_pipeline.html.erb`.
- Browser · `frontend/crm-request.ts`, `frontend/crm.tsx`, `frontend/style.css`, `frontend/workspace-request.ts`, `frontend/workspace.tsx`, `public/dfs-workspace.js`.
- Checks · `frontend/tests/workspace-rails.spec.ts`, `frontend/tests/workspace.spec.ts`, `spec/communication_gateway_docker_check.rb`, `spec/phase4a_workspace_docker_check.rb`, `spec/phase4b1_browser_fixture.rb`, `spec/phase4b21_pending_edit_check.rb`.
- Project records · `docs/FRONTEND_ARCHITECTURE.md`, `docs/PROJECT_PROGRESS.md`, `docs/PHASE_4B21_CRM_INTEGRITY_REPORT.md`.
- Screenshots · `docs/phase4b21-screenshots/pipeline-1440.png`, `docs/phase4b21-screenshots/leads-768.png`, `docs/phase4b21-screenshots/leads-390.png`.

## Review handoff

Keep the existing release gates. Distributed rate limiting, representative PostgreSQL search performance and independently durable auditing remain production requirements. The phase did not add indexes or live integrations. Use the suite above for focused independent verification before approving Phase 4B.3.
