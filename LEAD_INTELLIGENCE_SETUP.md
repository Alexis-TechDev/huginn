# DFS Lead Intelligence System

By DFS DevForge. Forge Skills. Build Solutions.

The supplied logo is stored at `public/dfs-brand/devforge.png`. The favicon, touch icon and app icons are scaled from that master, and the workspace links its own manifest.

This is an additive Rails extension. Existing Huginn agents, events, users and scenarios remain in place.

## Huginn discovery workflow

### Customer-intent receivers

Use a Lead Discovery Agent per business or source policy. Set `business` to
`devforge` or `properties` to scope a receiver. Leaving it blank allows either
business the agent owner belongs to. Example receiver options:

```json
{
  "business": "properties",
  "provider_agent_ids": [],
  "intent_filters": {
    "locations": ["Nigeria", "Port Harcourt", "Rivers State", "Lagos", "Abuja"],
    "location_mode": "prefer",
    "keywords": ["land", "residential plot", "property", "real estate"],
    "exclude_keywords": ["auction"],
    "request_phrases": ["abeg find me"]
  }
}
```

Locations default to the five terms above. A matching mention or supplied
location adds 10 points to the rule score. Set `location_mode` to `require` to
exclude posts with no matching location. `keywords` is an any-match include
list. `exclude_keywords` rejects any match. `allowed_hosts` and
`blocked_hosts` use exact domains and their subdomains. `languages` uses
publisher-provided tags such as `en` or `en-NG`. With that filter enabled,
untagged posts are skipped. Leave the list unset for sources without language
metadata. `request_phrases` extends the built-in English demand cues with
literal phrases. The service vocabulary remains primarily English.

Polling remains a property of the collector. The Hacker News Freelance Agent
uses the official public API, accepts a monthly freelance thread ID and
bounded comment count/age, and offers a configurable Huginn schedule. Connect
it to a DevForge receiver. Update the thread ID when the new thread opens.
The collector's health tracks the last successful poll independently of lead
count. Inspect agent Logs for API failures, buyer counts and skipped posts.
[Official Hacker News API](https://github.com/HackerNews/API)

The local configuration also uses an RSS Agent for
[WordPress Jobs](https://jobs.wordpress.net/feed/) and a DevForge receiver
that requires project, contract, or freelance terms and excludes common
staffing terms. Check the listing type and status before contacting anyone.
The Alexis Prime Properties buyer receiver is ready for an approved source.

### Authorized source configuration

The examples below use the existing Jq Agent. Set `USE_JQ=jq` where it is
not already enabled and install the jq executable if your image lacks it.

**Brave Search.** Use the Website Agent in JSON mode, followed by a Jq Agent
and a business-specific Lead Discovery Agent. Enable it only with a Brave
plan that permits this automated use and storage of results, and use sites
whose terms permit your intended use. Use focused terms with location in the
query, such as `"looking to buy land" "Port Harcourt"` or
`"looking for a web developer" Lagos`. Add a worldwide search by leaving
out the place term. Search snippets warrant manual verification at their
original source. Store the API key as a Huginn credential named
`brave_search_key`. Example Website Agent options:

```json
{
  "url": "https://api.search.brave.com/res/v1/web/search?q=%22looking%20to%20buy%20land%22%20%22Port%20Harcourt%22&search_lang=en&count=10",
  "type": "json",
  "mode": "on_change",
  "expected_update_period_in_days": "3",
  "disable_redirect_follow": true,
  "headers": {"X-Subscription-Token": "{% credential brave_search_key %}", "Accept": "application/json"}
}
```

Use Jq Agent filter `.web.results[]? | {url,title,content:.description}` and
set the receiver's `allowed_hosts` to the approved discussion domains.
Leave missing author, post date and post language unset. The query language
is a search preference and does not establish the returned post's language.
[Brave endpoint](https://api-dashboard.search.brave.com/api-reference/web/search/get) ·
[Brave terms](https://api-dashboard.search.brave.com/documentation/resources/terms-of-service)

**Reddit Data API.** Use the same Website → Jq → Discovery pattern only after
Reddit approves commercial discovery use and persistence. A registered OAuth
client, approved access, a valid bearer token with read scope, and an
identifying user agent are required. Rotate or refresh the token through your
approved OAuth integration. Use one collector per approved subreddit/query.
Example options, with the subreddit placeholder replaced by an approved one:

```json
{
  "url": "https://oauth.reddit.com/r/APPROVED_SUBREDDIT/search?q=%22looking%20to%20buy%20land%22&restrict_sr=true&sort=new&t=month&limit=25&raw_json=1",
  "type": "json",
  "mode": "on_change",
  "expected_update_period_in_days": "3",
  "disable_redirect_follow": true,
  "user_agent": "HuginnLeadIntelligence/1.0 (replace with approved app identification)",
  "headers": {"Authorization": "Bearer {% credential reddit_read_token %}", "Accept": "application/json"}
}
```

Jq filter:

```jq
.data.children[]?.data |
select((.permalink // "") | startswith("/r/")) |
select(.author != "[deleted]" and .selftext != "[removed]" and .selftext != "[deleted]") |
{url: ("https://www.reddit.com" + .permalink), title, content: .selftext, author,
 date_published: (if (.created_utc | type) == "number" then (.created_utc | floor | todateiso8601) else null end)}
```

Confirm deletion/retention handling and whether content may be sent to any
AI provider before enabling this collector.
[Reddit API access](https://developers.reddit.com/docs/guides/faq) ·
[Search endpoint](https://www.reddit.com/dev/api/#GET_search)

For Nigerian property marketplaces, use an authorized feed or written vendor
permission. Nigeria Property Centre's buyer-request feed is subscription
gated and its terms restrict automated viewing without consent. It is not
configured here. [Nigeria Property Centre terms](https://nigeriapropertycentre.com/terms-of-use)

### Collector setup

The local admin workspace initially has **CRM Lead Discovery** connected to
daily [Standstill UK IT services](https://standstill.uk/cpv/72/feed.xml) and
[real estate services](https://standstill.uk/cpv/70/feed.xml) feeds. These
publish procurement notices. Eligibility and deadlines are checked on the
original notice before any outreach. Contains public sector information
licensed under the Open Government Licence v3.0.
[Publisher's feed directory](https://standstill.uk/alerts/)

1. In **Agents**, create a **Lead Discovery Agent**. Use a user with a CRM
   membership in each business that should receive its leads.
2. Create one **RSS Agent** per approved public RSS or Atom feed. Set `url` to
   the publisher's feed URL, keep cleaning enabled, and select a schedule suited
   to the publisher's limits. Select these agents as sources on the discovery
   agent. Run a collector manually once and inspect its Events and the discovery
   agent's Logs before scheduling it.
3. A **Website Agent** can also supply records for a permitted public site.
   Configure extraction to emit one event per conversation with an absolute
   original `url`, `title`, and `content` or `description`. Optionally
   provide `author` and `date_published`. Select it as an additional source.
4. Check **Lead Intelligence** for qualified results. Deduplication is scoped to
   the Huginn account, across its businesses and connected collectors, using the
   normalized conversation URL. The first original URL remains in the CRM.
   Use a post's permalink for sources that expose multiple posts on one page.
5. For optional AI analysis, create one **OpenAI LLM Agent** per provider. On
   the discovery agent set `provider_agent_ids` to an array of their IDs, in
   primary-to-fallback order. Leave both provider agents unscheduled and
   unlinked. Configure the model and JSON response format (`json_object`).
   For OpenAI use `https://api.openai.com/v1` and a Huginn credential reference
   for the API key. For local Ollama use a model already pulled into Ollama,
   a reachable base URL such as `http://host.docker.internal:11434/v1` for
   Docker Desktop. Enable `keyless_ollama` and leave the key blank for a local server. Restrict network access to the Ollama service.

If no provider is configured or all configured providers fail, rules score
and draft qualified items. The discovery agent retains Hot (80–100), Warm
(50–79), and Cold (20–49) records. Irrelevant items are counted in the agent
log. Drafts are displayed for manual review. The only outbound messages from
this pipeline are internal lead alerts when separately configured. The existing
alert timestamp is claimed before delivery to prevent duplicates. Delivery
failures need operator review and are not automatically retried.

Run Docker verification using Rails runner with
`spec/lead_discovery_docker_check.rb` and set `LEAD_DISCOVERY_SAMPLE` to the
mounted `spec/data_fixtures/lead_discovery_sample.xml`. For a separate live
connectivity check, set `LEAD_DISCOVERY_LIVE_FEED` to an approved feed URL.
Both checks roll back verification records and suppress live alert delivery.

## Scan sources from the CRM

The **Add an approved public RSS/Atom source** form registers a feed for one
business. **Scan sources now** processes enabled sources and reports entries
scanned, new leads, duplicates, irrelevant and invalid entries, and source
failures. A source's last scan time updates after successful processing.
Use the publisher's final HTTPS URL because the direct scanner does not follow
redirects. Each run reads up to 50 entries per feed.

The local stack also supports running the same scanner from PowerShell in the
Huginn source directory:

```powershell
docker compose --env-file .env.lead-local -f docker/single-process/lead-intelligence.local.yml exec -T web bundle exec rake lead_intelligence:scan
```

The scheduled Huginn collectors and CRM manual scanner share the CRM's
conversation deduplication. Run the transactional source-form and scanner
checks with Rails runner using `spec/feed_scanner_docker_check.rb`.

## Local setup

## Setup
1. Configure Huginn normally following its README and `.env.example`. Requires supported Ruby, Rails, DB and background worker.
2. Set environment variables below, then run `bundle exec rails db:migrate`.
3. Start the Huginn web and background worker processes as in `Procfile`.
4. Sign in to Huginn and open `/lead_intelligence`.
5. Add approved public HTTPS RSS/Atom feeds for each business, then press **Scan sources now**. For regular scans schedule `bundle exec rake lead_intelligence:scan` (e.g. every 10 minutes via cron).
6. Optional: use authenticated Huginn session plus `X-Lead-Ingest-Token` header to POST `/lead_intelligence/ingest` with JSON `{ "lead": { "business":"devforge", "source":"public forum", "source_url":"https://example.org/post/123", "content":"Looking for a website developer" } }`. This endpoint is for authenticated internal ingestion, not unauthenticated external webhooks.

## AI and internal alerts

Run `bundle exec rake lead_intelligence:configure_ai USER_ID=<owner-id>` in the configured Rails container to install unscheduled OpenAI and Ollama profiles. Edit each profile in Huginn to match your available model. Supply the Huginn credential `openai_api_key` or configure OPENAI_API_KEY before installing the profile. For Docker Desktop, Ollama must accept worker connections at http://host.docker.internal:11434/v1 and have the selected model installed. Run the task again with PROVIDERS=openai,ollama (or either name alone) to select the order on all discovery receivers for that owner. An explicitly empty PROVIDERS selects local rules. Alternatively set provider_agent_ids on individual receivers. Profiles default to a 20-second request timeout and one retry per provider. Set lead_retry_limit to 0, 1 or 2.

For Telegram set LEAD_TELEGRAM_BOT_TOKEN and LEAD_TELEGRAM_CHAT_ID for the internal review chat. For SMTP set LEAD_ALERT_EMAIL to the internal reviewer, EMAIL_FROM_ADDRESS to the verified sender, and SMTP_SERVER, SMTP_PORT, SMTP_USER_NAME, SMTP_PASSWORD and SMTP_AUTHENTICATION for the relay. Configure SMTP_SSL or SMTP_ENABLE_STARTTLS_AUTO for the relay. Set LEAD_CRM_URL to the CRM origin your reviewers can reach. Apply private Compose environment changes by recreating web and worker. Use internal destinations for this installation.

Each channel claims each qualified lead before contacting its transport. The CRM detail page records sent or unconfirmed. A worker interruption can leave a claim pending. Check transport records before manual recovery. Discovery does not resend ambiguous deliveries or contact prospects.
