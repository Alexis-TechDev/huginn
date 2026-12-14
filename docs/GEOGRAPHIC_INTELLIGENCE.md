# Geographic Intelligence

Phase 4B.3A introduces geographic targeting configuration. Authorized company owners, company administrators and active system administrators can open Geographic targeting from their workspace or company administration. Company registration can continue into geography after the company and its initial Owner membership commit. Phase 4B.3B applies these settings during discovery and qualification and exposes the latest decision on the lead profile. Broader discovery history remains scheduled for Phase 4B.3C.

## Phase 4B.3B policy evaluation

Commercial classification checks buyer or service intent before geographic evaluation. The evaluator uses original named-place statements and source metadata. It records residence, business location, original post location, requested service, property, purchase and delivery destinations separately. Remote service requires an explicit statement. For property leads, purchase destination takes precedence over property location. For other requests, the order is service destination, delivery destination, business location, residence and post location. An explicit exclusion in the relevant dimension takes precedence over an inclusion. Unclear exclusions require review. Conflicting peer locations require review, while a child and its administrative ancestor are compatible.

Phase 4B.3B.1 checks exclusions across the source's applicable dimensions before applying this inclusion order. Purchase and property locations apply to property sourcing. The buyer's residential or business address does not determine property eligibility. For service opportunities, stated service and delivery destinations, business location and residence all apply. A post location is a fallback when none of those service dimensions is present. Missing optional dimensions do not imply a location. An asserted but unresolved dimension, uncorroborated fallback metadata, or an uncertain radius or boundary requires review when it prevents clearing an exclusion. A reviewer interpretation cannot erase a source exclusion.

| Coverage | Qualification |
| --- | --- |
| Selected | An explicit location matches an enabled primary or secondary rule. A directly approved nearby place participates as its own rule. |
| Nationwide | The configured catalogue country and its known descendants qualify, with optional in-country targeting priorities. |
| International | Recorded policies qualify eligible places in explicitly selected markets, including selections across borders. The built-in DevForge default also accepts explicitly located international opportunities as secondary, after Nigeria and explicit remote service. |
| Global | A supported location outside explicit inclusions can qualify as secondary. Exclusions still apply and unresolved locations need review. |
| Remote only | Requires an explicit remote request and an eligible remote delivery scope, after clearing exclusions. Other modes can allow remote delivery while retaining their own market rules. |

Remote delivery can be disabled, limited to approved markets, worldwide, or limited to its own list of catalogue countries. The country list does not expand the company's local markets. Country-only requests need explicit, resolved service or counterpart locations and all stated applicable locations must be inside the allowed countries. A local delivery requirement must qualify under the market rules even when remote delivery would otherwise be available. Stored legacy remote consent maps to approved markets. The revision-zero DevForge preset explicitly allows worldwide remote delivery.

Strict matching requires explicit evidence at the relevant location. Flexible matching can use a recognized source metadata location when it is the applicable dimension, within the configured geography. Canonical administrative containment uses the offline catalogue parent relationships. No recommendation automatically adds a market. Radius rules compare catalogue reference points using great-circle distance with an inclusive edge. Missing points or uncertain containment remain unresolved. Manually named areas require corroboration by a recognized catalogue place and context.

Lead detail shows the decision reason, evidence provenance, market and policy revision. A catalogue match resolves a place name. Explicit claims and inferred metadata remain distinct from independently corroborated facts. The resolver requires recognized, consistent qualifiers. An unqualified ambiguous name can resolve only to a common administrative ancestor. Geographic rank does not change commercial score, contact readiness, or outreach eligibility. The workspace shows unknown for historical leads without evidence. An authorized company manager with lead access can append an interpretation of a source dimension against the current lead version, with a reason and a selected catalogue place. Its actor, timestamp, source, and policy revision remain in the audit record alongside unchanged original evidence. Corrections preserve drafts, approvals, consent and company policy.

The [Phase 4B.3B report](PHASE_4B3B_GEOGRAPHIC_DISCOVERY_REPORT.md) lists enforced entry points and verification evidence.

## Phase 4B.3A contract

- Rails rechecks company access on each endpoint. A write locks the active business, applicable membership and operator account, compares the submitted revision, then writes the policy and audit event atomically. A conflicting revision returns HTTP 409 for explicit reload. A no-op save adds no revision.
- Migration 20261213000004 adds one geographic policy row per company and one attributed event per saved revision. It adds no extension, backfill or geometry column. The original businesses have virtual defaults until their first authorized save. DFS DevForge starts with Nigeria as its primary market, international scope and remote services. Alexis Prime Properties starts with Rivers State and Port Harcourt. Existing classifiers and their buyer-intent checks continue independently.
- Rules store canonical, provider-qualified place IDs, display names and ancestor IDs for offline catalogue entries. Manual area labels and administrative context are marked as manually entered, with no verified hierarchy or radius center. The rules distinguish primary, secondary and excluded targets, administrative areas and radius circles, and strict and explicitly bounded flexible policies. Exclusion wins for overlapping administrative references. Suggestions never add a target automatically. Discovery enforcement, polygon data and geographic evidence from leads belong to later phases.
- The browser's current-location preview begins only on a button press, needs explicit permission, has a one-minute freshness limit and displays the device's reported accuracy. The browser computes proximity to public catalogue reference points locally after confirmation. The preview can be cleared and its coordinates never enter the policy, requests, logs, storage, analytics or audit. Permanent targeting uses a separately selected named place and explicit policy confirmation.

## Offline catalogue and limits

The registered adapter is an in-process offline catalogue. It has no external endpoint, network transport or API key. Search normalizes alternative spellings, and includes place type and context to distinguish duplicate names such as Lagos city and state. A lookup has a one-second execution limit and returns at most ten records. Rails applies per-user limits to lookup and save requests. The current production cache is per process. The immutable catalogue is loaded once per process, and responses carrying policy or search data use no-store.

The small fixture catalogue contains independently compiled place facts and rounded public reference points. It is provided under [CC0](https://creativecommons.org/publicdomain/zero/1.0/). City reference points use [Wikidata's CC0 structured data](https://www.wikidata.org/wiki/Wikidata:Licensing) for [Port Harcourt](https://www.wikidata.org/wiki/Q217432), [Lagos](https://www.wikidata.org/wiki/Q8673) and [Abuja](https://www.wikidata.org/wiki/Q3787). Administrative context includes [Rivers State](https://www.wikidata.org/wiki/Q503923) and [Lagos State](https://www.wikidata.org/wiki/Q6053526). Rivers State publications corroborate [Rukpokwu in Obio/Akpor](https://moic.rv.gov.ng/the-revived-6-grassroot-model-phcs-and-healthcare-delivery/) and [Igwuruta, Omagwa and Aluu in Ikwerre](https://moic.rv.gov.ng/wobodo-concludes-wards-visit-ready-for-development/).

Nearby relationships are curated recommendations for the fixture, with within/outside labels based on the recorded administrative hierarchy. The dataset supplies neither municipal polygons nor a coverage guarantee. Radius rules are available for catalogue entries that have a public reference point. Outside the catalogue, enter a named area manually. Browser geolocation requires a secure context and a browser grant. [Geolocation standard](https://www.w3.org/TR/geolocation/)

## Phase 4B.3B.2 interpretation and evidence history

A bounded Rails interpreter identifies the assertion and its geographic role before catalogue lookup. Evidence carries the original excerpt, clause context and assertion type. Negation, questions, hypothetical or conditional language, historical statements and references stay distinguishable. A qualified place name does not establish that a source claim is true. Unsupported statements that bear on an applicable restriction require review. The interpreter uses controlled English patterns and the limited offline catalogue. Natural-language coverage outside those patterns is unverified.

Purchase and property location describe the same prospective property transaction. Conflicting locations require review and a compatible parent area cannot hide a more specific restricted destination. A buyer's residence remains a separate dimension. Service and delivery locations are checked alongside the company and prospect locations for applicable exclusions. Remote eligibility requires an affirmative delivery statement. A reference location cannot establish the country of a prospect or delivery.

New discovery records the source publication time when provided and the time Rails observed each source fact. Re-assessment records a fresh execution time and retains the original observation for matching source evidence. An unavailable original observation remains unknown. The decision row records its creation time. Reviewer events record their own timestamp, reason, actor, lead version, place, source dimension and policy revision. The latest attributed interpretation for each dimension coexists with others. A replacement records the earlier decision it supersedes. Each interpretation is re-evaluated under the current policy. Source exclusions and unresolved exclusions remain in force. Legacy decisions using unaudited overrides require review in the lead display and geographic ordering. Their stored decisions and evidence are preserved.


## Phase 4B.3A verification and rollout

| Check | Result |
| --- | --- |
| Geographic Rails and PostgreSQL | 20 checks passed, including onboarding during a provider outage, lookup deadline and throttling, cross-company denial, revocation, inactive companies, concurrent edits, audit history, and exclusion and radius validation. |
| Gate A | 60 workspace and six pending-edit checks passed. |
| Chrome and Gate B | 24 tests passed with zero skipped. Five cover geographic onboarding settings, keyboard and mobile interaction, accessibility checks, temporary location privacy and failure recovery. The 19 existing tests include real two-editor revocation. |
| Assets | Workspace build, TypeScript and formatting checks passed. |

Migration 20261213000004 was applied to disposable PostgreSQL only. Existing profiles and policies need no backfill. A future rollout requires separate migration authorization and an updated workspace asset build. Real-device geolocation, production catalogue coverage and a live provider were outside these checks. Geographic prospect discovery, full boundary geometry and maps remain deferred. The [mock gateway lock-order finding](PHASE_4B24_SECURITY_REPORT.md#open-finding--mock-only-gateway-claim-versus-intent-revision) stays open before live email delivery.

## Targeting and onboarding

Store a versioned policy per active company with primary and secondary markets, explicit inclusions and exclusions, approved nearby-area expansion, and optional radius. Represent country, administrative region, city, town and neighbourhood using provider-qualified place IDs with display labels and administrative parents. Support nationwide, international, global and remote-service criteria. Exclusions override matching inclusions. A radius is a separate rule from an administrative boundary.

Keep targeted area, buyer location, purchase destination, service area and source location distinct. A lead outside a market can qualify when verifiable purchase intent is inside it. Business-intent qualification still applies. Preserve exact source URLs and cite source evidence for each geographic match. Label verified, inferred and unknown evidence. Strict policies deny ambiguous matches. Flexible policies allow only expressly configured expansions.

Browser location requires an explicit action and device permission. It creates a temporary session search, with freshness and accuracy checks and a manual fallback. Keep precise coordinates out of company profiles, logs, notifications, analytics, AI prompts and retained search records. Use area-level reporting and approximate map markers where possible.

## Provider and application boundaries

Use a Rails adapter with allowlisted endpoints and shared egress policy, bounded autocomplete and nearby queries, debounce and cancellation in the browser, provider and company quotas, and provider-specific cache retention. Suggestions include administrative parents and distinguish nearby from in-boundary. Operators explicitly accept expansions.

- Evaluate Pelias with imported OpenStreetMap and other licensed datasets for autocomplete, checking Nigeria coverage, data freshness, cost and attribution. [Pelias autocomplete](https://github.com/pelias/documentation/blob/master/autocomplete.md) · [OpenStreetMap attribution](https://osmfoundation.org/wiki/Attribution_Guidelines)
- Public Nominatim prohibits autocomplete. Evaluate a separately authorized hosted or self-hosted offering for search and reverse geocoding. [Nominatim usage policy](https://operations.osmfoundation.org/policies/nominatim/)
- Evaluate GeoNames as a gazetteer supplement. Google Places is an optional managed provider with use-specific storage and attribution restrictions. [GeoNames data](https://www.geonames.org/export/) · [Google Places policies](https://developers.google.com/maps/documentation/places/web-service/policies)
- Use existing PostgreSQL with indexed PostGIS geography for radius and geometry for administrative boundaries if the deployment supports the extension. Rehearse on an isolated copy. An authorized region catalogue and bounded geodesic radius calculation can support initial coverage. Leaflet and MapLibre are renderer candidates. [PostGIS distance filtering](https://postgis.net/docs/ST_DWithin.html)

Record policy revision, area reference, provenance, match dimension and confidence. Before discovery persistence, recheck the locked company, actor membership, source, policy revision and future entitlement reservation. Provider calls run outside that transaction. Reports distinguish unknown location from a confirmed mismatch. The System Admin needs health, coverage, quota and cost data without visibility into private location searches.
