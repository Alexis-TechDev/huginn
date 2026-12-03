# DFS V2 frontend architecture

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

Playwright uses installed Chromium or the executable selected with `DFS_CHROME_PATH`. The specs use a synthetic fixture endpoint and the compiled browser assets. The Docker Rails runner checks real Devise sessions and PostgreSQL on the disposable `dfs1b_checks` database. Its test data is transaction-scoped. Run `bundle exec rails runner spec/phase4a_workspace_docker_check.rb` there with production CSRF behavior enabled.

Compiled assets are generated under `public/dfs-v2/`. Serve them through the same static-file configuration used by the DFS logo and current stylesheets. Run `rails assets:precompile` for a combined asset build. The Docker recipes use the npm lockfile and install build dependencies. Modern browsers are required by ES modules, native dialog and Tailwind 4. The original Rails brand assets supply the logo and favicon.

## Authorization and contract

`GET /workspace/overview.json?business=devforge` accepts a Rails session. The server reads active memberships on each request and returns 403 for an unavailable workspace and 401 after sign-out. Omitting the business selects the first available workspace by name. The response is private and non-cacheable. It contains the display username, allowed workspace keys/names, selected key, four counts, and eight recent lead summaries. Lead summaries allowlist title, source, priority, score, stage and a relative Rails link. Content, contact details, credentials, evidence and provider state stay out of this contract.

The lead query shares the existing owner/assigned reviewer visibility logic. Assignment visibility requires management membership in the same active workspace. The selector supplies a requested business key and every read independently authorizes it.

Sign-out uses a native Rails form with a CSRF token and DELETE method override. Sign-in, account settings, detail views and other writes use current Rails routes. The native fallback links directly to the existing CRM when the script is unavailable. A React render error, failed fetch or expired session has a recovery path. Root continues to open the current CRM and its overview links to V2.

## Phase 4B handoff

Extend page-specific contracts only as feature screens are implemented. Preserve business and per-record permissions on each endpoint. The V2 filters currently operate on the eight returned rows. Full search, pagination, pipeline actions, timelines, source activity, integration diagnostics and charts need separately scoped backend and UI work. Existing CRM links serve those workflows during Phase 4A. Maintain the existing release gates for mailbox ingestion, delivery and Sellbird.
