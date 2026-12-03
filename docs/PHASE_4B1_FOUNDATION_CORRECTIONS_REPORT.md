# Phase 4B.1 frontend foundation corrections

Reviewed baseline `d1e39419eee3071cd12b95dc9b6de1d2e5e48f3b` on `dfs-intelligence-v2`.

| Independent review finding | Resolution |
|---|---|
| Medium · Wrong workspace response accepted | The client validates metadata, counts, recent leads and same-workspace Rails paths before rendering. Explicit business must match the response. Default selection must be in the returned membership list. Zero memberships require a null selection and overview. |
| Medium · Links silently lost business scope | Lead Management, Live Discovery, Approvals and Follow-ups stay inactive until scope is confirmed. The fallback is labeled **Open general CRM**. |
| Medium · Pending fetch could stall the shell | A configurable 15-second default deadline covers response body parsing. Timeout, network, invalid response, session loss and denial have distinct feedback. Manual retry and supersession cancel prior work. |
| Medium · Browser and Rails tested separately | Added a real browser spec for Devise, the compiled Rails shell, both business datasets, scoped lead detail, legacy approvals, native sign-out and subsequent 401. |
| Low · Browser history lost workspace selection | Deliberate changes create history entries. Back and Forward request and validate the selected scope. The first default selection replaces its URL, preserving scope on refresh. |
| Low · Formatting varied across platforms | Git explicitly uses LF for the frontend. The existing Prettier check is documented as formatting, alongside separate TypeScript and build checks. |
| Low · Mobile obscured lead details | The compact header keeps the DFS mark visible. Smaller two-column metrics leave space for rows that show title, priority, score and stage. Desktop retains the table. |

The Rails application had no enforced CSP on the workspace HTML in the reviewed configuration. The workspace action now enforces same-origin scripts, styles, images, connections and form destinations. It denies objects, framing and base URL overrides. The policy is confined to the workspace shell. Existing Devise, no-store responses and server-side membership/ownership checks are still in effect.

## Files

- `frontend/workspace-request.ts` validates responses and manages selection, history, cancellation and timeout.
- `frontend/workspace.tsx`, `frontend/overview.tsx` and `frontend/style.css` handle navigation, screen states and responsive overview presentation.
- `app/controllers/workspace_controller.rb` and `app/views/workspace/show.html.erb` define the workspace CSP, deadline setting and fallback.
- `frontend/tests/workspace.spec.ts`, `frontend/tests/workspace-rails.spec.ts`, `spec/phase4a_workspace_docker_check.rb` and `spec/phase4b1_browser_fixture.rb` cover the browser and Rails contracts.
- `.gitattributes`, the frontend architecture and progress docs, and the three screenshots capture build and UI evidence.

## Verification

TypeScript, Prettier and the frontend build passed. All eight synthetic Chromium tests passed, including mismatch and malformed responses, delayed supersession, scoped links, Back/Forward, refresh, timeout and retry. The three viewport checks passed automated axe checks and exercised keyboard navigation.

The isolated PostgreSQL-backed Rails suite passed 19 assertions, including active membership, role downgrade, workspace deactivation, revocation, CSP, private caching, CSRF and legacy navigation.

The real Chromium smoke test passed through a loopback relay to the isolated Rails server. It signed in through Devise, rendered the compiled workspace against real PostgreSQL fixtures for both businesses, opened the Properties lead detail and legacy approvals, signed out through the form and received 401 on the next overview request. The enforced workspace policy produced no violations during that flow. The first run reached the correct screen after the five-second assertion window on a cold server. Increasing the test-only assertion budget to 20 seconds let the test cover the whole flow. The application deadline remains 15 seconds.

## Screenshots

Synthetic data captured on [desktop at 1440px](phase4b1-screenshots/overview-1440.png), [tablet at 768px](phase4b1-screenshots/overview-768.png) and [mobile at 390px](phase4b1-screenshots/overview-390.png).

## Readiness

The frontend foundation is ready for architectural review before Phase 4B.2. Keep review and mutation endpoints behind server-side workspace and record authorization. The current overview filter covers the returned recent leads. Full CRM search, editing and dedicated approval screens belong to later phases. Verification covered Chrome and isolated Rails. Other browser engines, screen readers and production proxy configurations require separate verification.
