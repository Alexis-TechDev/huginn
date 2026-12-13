# Phase 4B.2.3 · Multi-company consolidation

This phase builds on checkpoint `48c7f9efecb58834afd595db1cb7948791cace67` on `dfs-intelligence-v2`. It consolidates company administration, client search profiles, scoped discovery and persistent storage.

## Company administration and discovery

System admins grant one role per user and active company. The transaction locks the business before checking for an existing membership, and the database enforces uniqueness on user and business. Duplicate grants preserve the existing role. Successful grants log actor, recipient, company and role. Membership editing and revocation remain outside this UI. System administrators create and edit client profiles. Creation and the initial Owner membership share a transaction. Profile fields supply matching terms, with length and count limits. Stable generated company keys are unique. Client discovery requires an explicitly scoped source and current membership. Source evidence remains with the lead. Client fingerprints distinguish companies and suppress repeats within a company for the same user.

| Surface | Client support and limits |
| --- | --- |
| Workspace, CRM, pipeline, approvals, reporting | Workspace selection uses active memberships. CRM and reporting use the authorized lead scope. |
| Lead qualification and sources | Company-specific term matching on explicit discovery sources. Both built-in companies retain their original classifiers. Legacy customer-source platforms remain bound to their original business keys. |
| Follow-up and communication | Existing ownership, approval, consent and suppression controls apply. Inbound email is restricted to the original business keys. |
| AI providers and budgets | Clients use explicitly matched receiver configuration. The unscoped receiver fallback is reserved for the original business keys. |
| Integrations and Sellbird | Company-keyed integration storage exists. Client-specific provisioning and Sellbird operational compatibility require separate verification. |
| Huginn agents and scheduling | Agents remain user-owned. Creating a company does not provision agents or credentials. |

## Persistent database and recovery

The local cutover used a dedicated PostgreSQL volume. The initial restore matched fingerprints for all 20 source tables. A separate restore of the encrypted pre-cutover archive matched counts across all 38 tables in the migrated schema.

The reconciliation procedure restored the preview into an isolated database and checked identity uniqueness, account status, membership scope and record ownership before writing. The mapping transaction preserved the original owner's record relationships and assigned a distinct identity to the imported account. Verification confirmed that the imported account carried only its approved membership and received no system-wide privileges. Obsolete authentication state was invalidated during the transition.

For a routing rollback, return traffic to a verified preview instance. If the preview database requires recovery, restore its encrypted archive into a fresh isolated database first. Preserve writes made since the transition before rolling back the persistent database.

## Verification status

The workspace TypeScript check passed. Both rebuilt frontend asset hashes matched the files in the persistent Rails container. Feed URL validation restricts sources to public HTTPS without user information or fragments. The scanner checks all resolved addresses against reserved ranges, pins the connection address, validates TLS, rejects redirects, bounds read and connection times, and caps bytes and entries. The XML parser disables network access and rejects DTDs. The application gives new clients no inherited global email or Telegram destinations and keeps providers and integrations scoped by explicit company configuration.

| Check | Result |
| --- | --- |
| Gate A and workspace regression | 60 workspace and 6 pending-edit assertions passed on disposable PostgreSQL. |
| Gate B and browser regression | 19 Chrome tests passed, including the real Rails two-editor authorization denial. |
| Company access | System-admin authorization, CSRF, invalid roles, forged users and companies, inactive companies, and concurrent duplicate grants passed. |
| Re-analyze and draft integrity | 14 assertions passed. |
| Communication authorization and mock recovery | 30 gateway and 3 recovery assertions passed. |
| Dynamic profiles and discovery | The Rails request and PostgreSQL checks passed with synthetic RSS and Atom, including seller rejection, edited keywords, duplicate handling, inactive companies and original source URL preservation. |
| Persistent restart smoke | An explicitly synthetic company and Owner membership survived a controlled PostgreSQL restart and were removed after verification. |

The sign-in route returned HTTP 200 after the local relay was ready. The relay bound only to loopback. Workers and schedulers stayed stopped, and the global communication stop stayed enabled.

Live Rails smoke tests verified authorized workspace, lead, agent and administration access, as well as cross-company and system administration denial. The checks used authenticated sessions. Interactive password entry was outside the smoke test.

After a controlled PostgreSQL restart, local sign-in and authenticated access checks passed again. Nine original tables, including leads, agents, credentials, company profiles, events and links, matched the pre-cutover rollback copy row for row. The encrypted post-cutover archive passed decryption and byte comparison.

The consolidation commit follows Phase 4B.2.2 directly. Independent review and the production release gates still apply.
