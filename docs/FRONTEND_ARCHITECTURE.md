# DFS V2 frontend architecture

The company Telegram form extends the Rails System Admin company route. Credential entry is write-only and provider state comes from Rails. Company workspace model probes target explicitly authorized model profiles. Subsequent geographic selection, onboarding and checkout surfaces retain responsive layouts, Rails authorization and accessible loading, permission, unavailable and recovery states. [Implementation sequence](DEVELOPMENT_ROADMAP.md)

Legacy CRM navigation and forms use Rails authorization with `no-store` responses. The legacy pipeline's asynchronous stage change discards the protected document on access loss and invalidates pending work on page exit. Browser history restoration triggers a fresh Rails GET. Versioned conversation forms share the Rails CRM write lock order. Restrictive actions and provider events retain their own safety contracts. [Phase 4B.2.2 report](PHASE_4B22_LEGACY_SECURITY_REPORT.md)

The owner-only Re-analyze form submits the current CRM version. Rails rechecks authorization and version before applying the result, and provider computation runs outside the write transaction. The real Chrome regression covers denial in both editors after database-backed membership revocation. The legacy test uses deterministic drag events, and the V2 pipeline also exercises pointer-drag automation.

## Rails-hosted workspace

Rails serves the opt-in shell at `/workspace`. React 19 renders one application inside that HTML document. TypeScript 5 checks the components and esbuild generates a same-origin ES module. Tailwind CSS 4 compiles utility classes and the workspace stylesheet. The asset precompile task builds the workspace and the existing upstream JavaScript build remains separate. This choice fits the current npm and Docker build without adding a backend process or changing the Rails asset stack used by the CRM.

Use Node 20 or newer for frontend tooling. From the V2 checkout run:

```sh
npm ci --include=dev
npm run build:workspace
npm run typecheck:workspace
npm run lint:workspace
npm run test:workspace
```

Playwright uses installed Chromium or the executable selected with `DFS_CHROME_PATH`. The default browser checks use synthetic responses and the compiled assets. `lint:workspace` checks Prettier formatting and `typecheck:workspace` checks application TypeScript. Git enforces LF for frontend files on Windows and Linux. The Docker Rails runner checks real Devise sessions and PostgreSQL on the disposable `dfs1b_checks` database. Its test data is transaction-scoped. Run `bundle exec rails runner spec/phase4a_workspace_docker_check.rb` there with production CSRF behavior enabled.

Compiled assets are generated under `public/dfs-v2/`. Serve them through the same static-file configuration used by the DFS logo and current stylesheets. Run `rails assets:precompile` for a combined asset build. The Docker recipes use the npm lockfile and install build dependencies. Modern browsers are required by ES modules, native dialog and Tailwind 4. The original Rails brand assets supply the logo and favicon.

## Authorization and contract

`GET /workspace/overview.json?business=devforge` accepts a Rails session. The server reads active memberships on each request and returns 403 for an unavailable workspace and 401 after sign-out. Omitting the business selects the first available workspace by name. The response is private and non-cacheable. It contains the display username, allowed workspace keys/names, selected key, four counts, and eight recent lead summaries. Lead summaries allowlist title, source, priority, score, stage and a relative Rails link. Content, contact details, credentials, evidence and provider state stay out of this contract.

The lead query shares the existing owner/assigned reviewer visibility logic. Assignment visibility requires management membership in the same active workspace. The selector supplies a requested business key and every read independently authorizes it.

Sign-out uses a native Rails form with a CSRF token and DELETE method override. Sign-in, account settings, detail views and other writes use current Rails routes. The native fallback links directly to the existing CRM when the script is unavailable. A React render error, failed fetch or expired session has a recovery path. Root continues to open the current CRM and its overview links to V2.

## Workspace request lifecycle

The frontend validates the overview shape, membership list, selected business and generated lead paths before displaying data. An explicit business parameter must match the response. Rails still authorizes every request. Workspace-specific links become inactive until that request succeeds. The general CRM link remains available as a separate fallback.

Deliberate selection pushes history. Back and Forward reload from the URL. The first authorized default selection normalizes the current URL with replaceState. Each transition clears the previous overview and supersedes its request. A no-store fetch and AbortController cover cancelling network activity and ignoring obsolete results. Set the Rails environment variable `DFS_WORKSPACE_TIMEOUT_MS` to an integer in 100–120000 to adjust the deadline. The default is 15000 ms. Timeout, network failure, invalid responses, permission denial and session expiration each have their own recovery state.

Rails enforces a CSP on the workspace HTML document. Its scripts, styles, images, connections and forms are same-origin. Objects, framing and base URL overrides are denied. The workspace shell works with external compiled assets and its native Rails sign-out form under this policy.

## Real browser smoke test

Use a loopback-only isolated Rails server with compiled assets, production CSRF behavior and the disposable `dfs1b_checks` database. Keep automation workers off. Provide a generated `DFS_BROWSER_USER` matching `phase4b1_[0-9a-f]{16}` and a random `DFS_BROWSER_PASSWORD` to `bundle exec rails runner spec/phase4b1_browser_fixture.rb`. From the host, pass those same synthetic credentials and the loopback `DFS_BROWSER_URL` to `npm run test:workspace -- workspace-rails.spec.ts`. In cleanup, run the fixture script with the same username and `DFS_BROWSER_ACTION=cleanup`, then stop the isolated server. The smoke test is skipped when the URL is absent. Do not supply an operational account.

## Phase 4B handoff

Extend page-specific contracts only as feature screens are implemented. Preserve business and per-record permissions on each endpoint. The V2 filters currently operate on the eight returned rows. Phase 4B.2 provides server-side search and pagination, pipeline actions and a profile activity view. Source activity, integration diagnostics and additional charts need separately scoped work. Maintain the existing release gates for mailbox ingestion, delivery and Sellbird.

## Phase 4B.2 CRM contracts

Workspace navigation opens the lead list, pipeline and profile via the workspace shell. React uses bounded JSON requests to `/workspace/:business/leads` and its member route. Rails authorizes the route business and lead independently of the browser selection. The browser validates response scope and shape and sends the session CSRF token with a version on mutations. Under row locks the server compares that version and records the change with attributed activity in the existing review notes. See the [CRM and pipeline report](PHASE_4B2_CRM_PIPELINE_REPORT.md).

Phase 4B.2.1 extends the same record version to legacy CRM forms and stage drops. Writes lock the active business, current membership and lead in that order. The server rechecks reviewer assignment before accepting the expected version. A stale legacy note returns HTTP 409 with the current authorized record and submitted note. The V2 profile keeps independent form drafts across successful edits, requires an authorized refresh on conflict and discards protected data and drafts after denial, session expiration or workspace changes. History and page restoration trigger fresh authorization. See the [integrity report](PHASE_4B21_CRM_INTEGRITY_REPORT.md) for contract coverage and release gates.

## Multi-company administration

The Rails administration pages expose Companies and Company access. The V2 workspace selector continues to read active memberships from the overview endpoint.
