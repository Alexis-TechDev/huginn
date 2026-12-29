# DFS RevenueOS — R0-E Pre-R1 Infrastructure ADRs (`ADR-01` to `ADR-06`)

**Checkpoint:** R0-E Step 5 (Final)
**Status:** **`Working Baseline / Proposed` (Pending Final Owner Sign-Off)** — architectural proposals only; **zero** infrastructure changes, migrations, dependency additions, or implementation work have started.
**References:** [ARCHITECTURE_GAP_AUDIT.md](ARCHITECTURE_GAP_AUDIT.md), [docs/revenueos/README.md](../README.md), [DECISIONS_AND_BLOCKERS.md](../DECISIONS_AND_BLOCKERS.md), [dfs-database-governance](../../../.agents/skills/dfs-database-governance/SKILL.md).
**Locked Holds:** `R0-F`, `R0-G`, `R0-H`, `R1` remain **NOT AUTHORIZED**. `R0-SEC-F.2C-R2` remains **`Unresolved / Blocked`**.

---

## Summary Table

| ADR | Topic | Proposed Decision | Target Stage | Status |
| --- | --- | --- | --- | --- |
| **ADR-01** | Shared cache & rate-limit store | Rails 8 native **PostgreSQL Solid Cache** initially; Redis-compatible store as future scale-out candidate | Stage 2 | `Working Baseline / Proposed` |
| **ADR-02** | Private object storage | **S3-compatible private object storage** for production (local filesystem / MinIO adapter for dev/test) | Stage 2 / 5 | `Working Baseline / Proposed` |
| **ADR-03** | PostgreSQL Row-Level Security (RLS) | Server-side tenant scoping + composite FKs/indexes first (Stage 2.1–2.6); evaluate/enable **RLS in Stage 2.7** | Stage 2 | `Working Baseline / Proposed` |
| **ADR-04** | Vector retrieval (`pgvector`) | **Defer to Stage 5 (R2)**; retain PostgreSQL 18 `pgvector` as primary candidate (no separate vector DB in R1) | Stage 5 (R2) | `Working Baseline / Proposed` |
| **ADR-05** | Credential vault | **Rails encrypted credentials + AES-256-GCM envelope sealing** for R1; evaluate **OpenBao** in Stage 4/16 | Stage 3 / 4 / 16 | `Working Baseline / Proposed` |
| **ADR-06** | Backup key custody & recovery | Replace single-machine Windows DPAPI with **portable off-device encrypted key escrow** + disposable PG 18 restore rehearsal before any operational Stage 2 migration | Stage 0 / 2 gate | `Working Baseline / Proposed` |

---

## ADR-01 — Shared Cache & Multi-Worker Rate-Limit Store

- **Context:** `config/environments/production.rb:71` configures `config.cache_store = :memory_store` while `config/puma.rb:33-35` defaults to 2 worker processes, breaking Rails 8 `rate_limit` enforcement across Puma workers ([ARCHITECTURE_GAP_AUDIT.md](ARCHITECTURE_GAP_AUDIT.md)).
- **Decision:** Adopt Rails 8 native **PostgreSQL Solid Cache** initially so cache and `rate_limit` counters are shared across all Puma workers without adding a new Docker service or operational dependency. Keep a **Redis-compatible** store as an optional future scale-out `Candidate (Proposed)`.
- **Alternatives Considered:** Immediate Redis deployment (adds container/memory overhead on the 4-CPU / ~3.75 GiB Docker Desktop host and extra operational surface); leaving `:memory_store` (unacceptable multi-worker rate-limit bypass).
- **Consequences / Trade-offs:** Zero new infrastructure services in R1; slight write load on PostgreSQL (mitigated by dedicated Solid Cache table/retention limits); clean Rails `ActiveSupport::Cache` interface allows switching to Redis later without controller changes.
- **Trigger to Revisit:** Cache throughput, sub-millisecond rate-limit latency requirements, or high-concurrency pub/sub needs exceed PostgreSQL Solid Cache headroom.
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).

---

## ADR-02 — Private Object Storage

- **Context:** RevenueOS will store Business Brain uploads, invoices, proposals, and exports. Storing binary blobs in PostgreSQL bloats backups/WALs, while storing them on ephemeral container filesystems breaks portability and recovery.
- **Decision:** Use **S3-compatible private object storage** (private buckets, no public ACLs, server-authorized signed access) for production, paired with a local filesystem or local MinIO adapter for development and disposable test environments.
- **Alternatives Considered:** PostgreSQL `bytea`/ActiveStorage DB storage (bloats DB dumps and slows restore rehearsals); container-local disk storage (not portable or resilient).
- **Consequences / Trade-offs:** Keeps PostgreSQL lean and fast to back up; requires configuring S3-compatible bucket lifecycle, encryption-at-rest, and tenant-prefixed keys before storing customer files.
- **Trigger to Revisit:** Regional data-residency requirements, egress cost thresholds, or media-processing pipeline (ImageMagick/FFmpeg) volume in Stage 11.
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).

---

## ADR-03 — PostgreSQL Row-Level Security (RLS)

- **Context:** Multi-tenant SaaS introduces `CustomerAccount` → `BusinessWorkspace` → `Membership` on top of 33 existing DFS tables. Premature RLS policies on a rapidly changing schema can complicate migrations, background jobs, and Huginn workers.
- **Decision:** Enforce **server-side tenant scoping + database composite foreign keys, unique constraints, and tenant indexes first** during Stage 2.1–2.6, and formally evaluate and enable **PostgreSQL RLS in Stage 2.7** once the `CustomerAccount` → `BusinessWorkspace` schema stabilizes. RLS acts as defense-in-depth beneath Rails authorization, never as a substitute.
- **Alternatives Considered:** Enabling RLS from day 1 of Stage 2.1 (high migration friction with Huginn/ActiveJob worker roles); skipping RLS permanently (weaker defense-in-depth against missed query scopes).
- **Consequences / Trade-offs:** Faster, safer Stage 2.1–2.6 schema transition while preserving strong FK/application isolation; requires explicit session-context design (`SET LOCAL app.account_id` / `app.business_id`) and non-superuser DB role verification in Stage 2.7.
- **Trigger to Revisit:** Any cross-tenant leak risk found in Stage 2 negative isolation tests, or enterprise compliance requirements mandating DB-enforced RLS earlier.
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).

---

## ADR-04 — Vector Retrieval (`pgvector`)

- **Context:** Business Brain semantic retrieval (Stage 5, R2) requires vector embeddings and similarity search, whereas R1 (Stages 2–4) covers accounts, subscriptions, and billing with zero vector workloads.
- **Decision:** **Defer vector retrieval to Stage 5 (R2).** Retain PostgreSQL 18 **`pgvector`** as the primary `Candidate (Proposed)` so embeddings stay inside the single authoritative PostgreSQL database with tenant-scoped indexes; do **not** introduce a separate vector database in R1.
- **Alternatives Considered:** Installing `pgvector` or a dedicated vector DB (Qdrant/Pinecone/Weaviate) in R1 (premature operational complexity and extra tenant-isolation boundary before Stage 5).
- **Consequences / Trade-offs:** Keeps R1 lean and avoids maintaining a second datastore; requires verifying `pgvector` extension availability on the target PostgreSQL 18 image and confirming embedding model/dimensions during Stage 5 planning.
- **Trigger to Revisit:** Entry into Stage 5 (Business Brain & Knowledge Retrieval) or corpus scale exceeding single-node `pgvector` HNSW/IVFFlat performance.
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).

---

## ADR-05 — Credential Vault

- **Context:** Existing DFS services (`IntegrationWebhook`, `CommunicationGateway`) already use Rails encrypted payload sealing (AES-256-GCM). Full external secret-vault operations add deployment and key-unseal overhead during early R1.
- **Decision:** Use **Rails encrypted credentials + AES-256-GCM envelope sealing** (consistent with existing `IntegrationWebhook`) for R1 tenant integration credentials and provider references. Keep **OpenBao** (or a managed vault alternative) as a `Candidate (Proposed)` for formal Stage 4 / Stage 16 evaluation.
- **Alternatives Considered:** Deploying OpenBao in Stage 2 (adds HA/unseal/backup complexity before live third-party integrations are authorized); storing plaintext or `.env`-only customer secrets (unacceptable security risk).
- **Consequences / Trade-offs:** Reuses proven, tested repository encryption primitives in R1; requires strict key rotation procedures and portable off-device master-key escrow (see **ADR-06**).
- **Trigger to Revisit:** Activation of live payment/advertising credentials in Stage 4/12, automated secret rotation requirements, or Stage 16 security readiness review.
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).

---

## ADR-06 — Backup Key Custody & Recovery

- **Context:** Existing local recovery dumps and keys under `%LOCALAPPDATA%\DFS-Recovery` rely on Windows CurrentUser DPAPI ([docs/RELEASE_GATES.md](../../RELEASE_GATES.md), [ARCHITECTURE_GAP_AUDIT.md](ARCHITECTURE_GAP_AUDIT.md)). If the host Windows profile or machine is lost, DPAPI-encrypted backups become permanently undecryptable.
- **Decision:** Replace single-machine Windows CurrentUser DPAPI custody with **portable off-device encrypted key escrow** (e.g., offline hardware/password-manager-escrowed age/GPG/KMS passphrase independent of OS user profile) and execute a **verified restore rehearsal on a disposable PostgreSQL 18 container** (with row-count and constraint fingerprints) **before any operational Stage 2 database migration**.
- **Alternatives Considered:** Retaining Windows DPAPI for operational migrations (unacceptable single-point-of-failure data loss risk); storing unencrypted backups (violates security policy).
- **Consequences / Trade-offs:** Eliminates single-machine key lock-in and establishes auditable rollback safety for `dfs-local-persistent-pg`; acts as a hard prerequisite gate before any operational migration (does not block disposable-container development rehearsals).
- **Trigger to Revisit:** Before any operational database migration, before R1 pilot onboarding, and periodically during Stage 16 disaster-recovery drills (validating proposed RPO 15m / RTO 4h targets, currently `Unverified Assumption`).
- **Status:** `Working Baseline / Proposed` (Pending Final Owner Sign-Off).
