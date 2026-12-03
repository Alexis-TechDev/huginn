# Phase 4A frontend foundation

Reviewed baseline `0bcb3433f46391b118a92cb11cbd1dc70e5d37e0` on `dfs-intelligence-v2`.

## Architecture and delivered scope

Added an opt-in Rails-hosted React, TypeScript and Tailwind workspace at `/workspace`. The current CRM home links to it. An existing-CRM link in the initial HTML works if the bundle fails, and the running shell preserves direct access to CRM, approvals and Huginn pages. The current Rails navigation and branding provided the migration baseline. The local dashboard, Academy and communications reference assets informed the navy palette, section hierarchy and workspace placement. Their placeholder metrics and example conversations were omitted.

The interface includes a desktop sidebar, focus-managed mobile/tablet menu, top workspace selector, account and sign-out controls, responsive metric cards, a filterable recent-leads table, and loading, empty, forbidden, session-expired and retry states. It uses the official DFS icon already in the repository. Four overview counts and up to eight recent leads come from the Rails CRM query. No integration status is inferred.

Rails owns authentication, CSRF and authorization. A single no-store JSON endpoint allowlists the username, workspace identities and lead summaries. Every endpoint request rechecks active memberships. The lead scope shares the original owned/assigned reviewer logic. The browser keeps the selection in the URL and submits sign-out with Rails' native method override and CSRF token. [Architecture and commands](FRONTEND_ARCHITECTURE.md).

## Verification

- `npm run typecheck:workspace`, `npm run lint:workspace` (Prettier), and `npm run build:workspace` passed. Existing locked package versions were preserved.
- `npm run test:workspace` passed five Chrome tests. The runs checked 390, 768 and 1440 pixel layouts, no document-level horizontal overflow, skip link, drawer focus and Escape, filtering and scope-aware navigation, loading and retry, 403/401 recovery and missing script fallback. Automated axe WCAG A/AA checks reported zero violations on the three overview layouts.
- `spec/phase4a_workspace_docker_check.rb` passed 16 PostgreSQL-backed Rails checks in the isolated V2 runner. Coverage includes guest access, real Devise sign-in, owner/assigned visibility, cross-business denial, both workspace identities, revoked and missing membership, explicit field allowlisting, correct CSRF rejection and acceptance, sign-out, and 401 after session loss.
- The same Rails check returned successful responses for root, CRM, lead detail, approvals, Agents, Scenarios and Events, and served both compiled assets. `rake -P` showed both existing and workspace build tasks under asset precompile.
- Chrome tests use synthetic JSON and a test shell. The Rails integration runner checks actual Rails responses separately and rolls back its synthetic data. A cold Docker image build, other browser engines and screen readers were outside the verification performed.

### Visual evidence

The screenshots contain a synthetic browser fixture with no customer data. [Desktop 1440px](phase4a-screenshots/overview-1440.png), [tablet 768px](phase4a-screenshots/overview-768.png), [mobile 390px](phase4a-screenshots/overview-390.png).

## Compatibility and Phase 4B

The build uses Node 20+ and npm. The shell targets modern browsers with ES modules, Tailwind 4 and native dialogs. Docker recipes install the locked build dependencies, while compiled assets use the existing static-serving configuration. Asset serving was exercised in Docker with compiled files from the host build.

Phase 4B still needs dedicated V2 feature screens and scoped contracts for full search, pagination, pipeline editing, approvals, timelines, discovery, charts and integration diagnostics. Those workflows remain reachable in the existing CRM. The operational database was untouched and no new migrations are required. Sellbird, provider transports and outbound communication were outside the Phase 4A changes.
