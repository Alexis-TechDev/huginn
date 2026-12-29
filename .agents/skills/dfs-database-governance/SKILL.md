---
name: dfs-database-governance
description: Govern PostgreSQL schema, migration and data work for DFS RevenueOS. Use for tenant isolation in the data model, migrations, indexes, financial records, backups, or any command that could alter or destroy persistent data.
---

# DFS database governance

Read [AGENTS.md](../../../AGENTS.md), [dfs-architecture](../dfs-architecture/SKILL.md) and [docs/DATABASE_SCHEMA.md](../../../docs/DATABASE_SCHEMA.md) first. Database changes need explicit authorization; otherwise stay read-only.

## Authority and isolation

- **PostgreSQL is the single authoritative database.** Do not add a competing datastore for product records, audit or accounting evidence. Other stores (cache, queue, object storage, vector retrieval) are Proposed or Unresolved and need an architecture decision.
- **Tenant scoping:** every tenant-owned table carries the account and business scope it needs. Enforce it with foreign keys, composite keys where a child must match its parent's business, unique constraints and supporting indexes. Row-level security is an Unresolved candidate; use it only after an approved decision, as an addition to application checks.
- Pilot businesses are ordinary workspaces. Do not encode their identifiers in schema or seeds.
- Preserve identities, memberships, source links and history when moving data into the account hierarchy. Rehearse migrations first.

## Migrations

- Prefer additive, reversible changes. Provide an explicit rollback or restore plan before running any migration. Avoid long exclusive locks and data rewrites on large tables; split schema and data steps.
- Test on a disposable database or a restored copy, never on the persistent local data first. Verify row counts, constraints and indexes before and after, and record the evidence.
- Do not edit or rewrite applied migrations. The repository ignores `db/schema.rb`, so a fresh database replays migrations; keep them runnable in order.
- Do not run migrations, seeds or restores against operational data without explicit owner approval and a verified backup.

## Financial and audit integrity

- Store money as integer minor units with currency. Use atomic budget and credit reservations, idempotency keys with unique constraints, version-bound approvals, and linked adjustment entries instead of edits.
- Audit and ledger tables are append-only. Corrections are new records.
- **Never store** raw card numbers (PAN), CVV, PIN, banking passwords or one-time passcodes. Store only provider tokens and references, and never expose them to AI.
- Encrypt sensitive evidence with the existing Rails cipher and protected key custody. Do not log message bodies or secrets.

## Persistent data safety

- The persistent local PostgreSQL volumes, backups and recovery material are evidence. Do not stop, recreate, prune, restore over, or delete them. Do not run `drop`, `truncate`, destructive `delete`/`update` without a `WHERE` and a plan, `db:reset`, `db:drop` or volume removal without explicit owner authorization.
- Backup keys are held outside Git. Key custody and offsite restoration remain open items in [docs/RELEASE_GATES.md](../../../docs/RELEASE_GATES.md).
- Never print credentials or connection strings.

## Verify

Check concurrency, replay and rollback paths for any money or entitlement change, and run the checks in [dfs-testing-qa](../dfs-testing-qa/SKILL.md). Review under [dfs-code-review](../dfs-code-review/SKILL.md).
