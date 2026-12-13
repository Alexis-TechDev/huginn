# Geographic Intelligence

Phase 4B.3A introduces company targeting. Phase 4B.3B applies that targeting during discovery and qualification. Phase 4B.3C exposes review and discovery history. These are planned capabilities.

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
