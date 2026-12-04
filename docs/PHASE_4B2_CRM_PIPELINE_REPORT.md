# Phase 4B.2 CRM and sales pipeline

Approved baseline `722dafa0efab140f74e1dc518b61e475cfeeee3b` on `dfs-intelligence-v2`. Completed 2026-12-04.

## Features and architecture

The Rails-hosted workspace now has Lead Management, Sales Pipeline and Lead Profile views. Lead Management uses PostgreSQL search over title, source and original evidence, priority and stage filters, stable sorting, server counts and 20 records per page. The pipeline groups the existing Rails workflow stages and returns counts plus up to eight cards per column. Open a column in Lead Management for pagination. Stage changes support drag and drop with labeled select controls and a Move button for keyboard and touch. Mobile renders lead cards and stacks pipeline lanes.

The profile shows the original evidence and source URL, score and allowlisted qualification fields, owner, responsible reviewer, follow-up state and attributed activity. Source evidence and notes are plain text. Browser time is labeled and converted to an explicit instant before submission. Rails validates the calendar date and stores the instant using the existing UTC convention. The profile links to existing CRM actions, where the existing approval and communication rules remain authoritative.

## API and authorization

| Route | Contract |
|---|---|
| GET /workspace/:business/leads.json | Filtered paginated summaries, or bounded pipeline columns with `view=board`. |
| GET /workspace/:business/leads/:id.json | Allowlisted lead profile and latest 100 persisted review activity entries. |
| PATCH /workspace/:business/leads/:id.json | Exactly one stage change, human note, or follow-up schedule or clear operation. Requires an expected record version. |

Rails authenticates the Devise session, authorizes active membership against the business in the route and applies the existing `WorkspaceLeads` owner/assigned scope. Owned records are editable by members with access to that business. Assigned records require the existing owner or admin role and reviewer assignment. For writes, Rails locks the business, membership and target lead, checks its current version, and updates the lead and appends the actor-attributed activity together. An obsolete version returns 409. Supported destinations are the canonical statuses from the existing pipeline definition. Legacy aliases still display in their existing columns. Archived statuses remain visible in the lead list. No schema migration was required.

The API uses Devise, CSRF, no-store responses and structured errors. Queries and ordering are bounded and allowlisted. Rails limits read and write requests per authenticated user, bounds search terms and note size, and filters note/edit values from parameter logs. Lists exclude original evidence, drafts, communication contents and internal state. Detail links to external provenance permit HTTP(S) without URL credentials. Edits do not invoke providers or enqueue external work.

## Changed files

- Rails API and bootstrap in `app/controllers/workspace_leads_controller.rb`, `config/routes.rb` and `app/views/workspace/show.html.erb`. Log filtering in `config/initializers/filter_parameter_logging.rb`.
- React CRM and contract in `frontend/crm.tsx` and `frontend/crm-request.ts`. Workspace navigation, state, responsive styles and table reuse in `frontend/workspace.tsx`, `frontend/workspace-request.ts`, `frontend/style.css`, `frontend/components.tsx` and `frontend/tsconfig.json`.
- Targeted Rails checks in `spec/phase4a_workspace_docker_check.rb` and the real smoke test in `frontend/tests/workspace-rails.spec.ts`. The existing guarded fixture runner provides the synthetic users and leads.

## Verification

- TypeScript, Prettier and the frontend build passed.
- 41 Rails checks passed against the disposable PostgreSQL database. Coverage includes search, filters, paging, stage bounds, provenance, forged paths and payloads, ownership and reviewer restrictions, revocation, CSRF, conflict response, UTC follow-up storage, audit history and legacy routes.
- All eight Phase 4B.1 Chrome regressions passed. The real browser journey signed into Rails, used both workspaces, searched leads, opened a scoped profile, created a human note, scheduled a follow-up, moved a lead using the keyboard and drag and drop, entered legacy approvals and verified a 401 after sign-out. Two concurrent mutations with the same version returned one success and one 409, with one stage audit entry.
- The isolated synthetic browser account and leads were cleaned up. No operational migration or external outreach occurred.

## Visual evidence

The screenshots use synthetic records from the isolated Rails run. [Desktop pipeline at 1440px](phase4b2-screenshots/pipeline-1440.png), [tablet lead list at 768px](phase4b2-screenshots/leads-768.png) and [mobile lead list at 390px](phase4b2-screenshots/leads-390.png).

## Limitations and review handoff

The pipeline previews each column and links to the full paginated stage. The activity panel covers persisted CRM notes and mutations, without importing private conversation bodies. The V2 write endpoint requires a version. Existing legacy clients retain their prior update contract, so an old legacy form can still post an edit without a version. Rails rate limits currently use the configured cache, which is process-local in the local production configuration. Distributed throttling and representative production search performance need separate verification. Browser coverage used Chrome and synthetic data.

Ready for independent architectural review. Keep production and live-communication release gates in place. Phase 4B.3 awaits approval.
