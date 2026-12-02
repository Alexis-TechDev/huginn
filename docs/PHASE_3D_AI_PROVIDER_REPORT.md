# Phase 3D — AI provider management

Date: 2026-12-02. Baseline: d84d923c08ba9ac3917948bf8c31dd5b0b282155.

## Implementation

Rails/PostgreSQL remains authoritative. AiManagement adds business policies, ranked model profiles, durable request reservations and audits. It reuses IntegrationHub business-manager authorization and existing Huginn credential references. It never changes CRM ownership, consent, approvals, conversations or sending state.

Policies default to Ollama, qwen2.5:1.5b, 100 logical requests per UTC calendar month and zero monetary budget. Profiles begin disabled. Managers explicitly enable allowed tasks/models; rank determines preference and fallback order, limited to three candidates and one attempt each. An existing owned local structured Ollama agent can be selected by model. This discovers configuration, not proof of an installed/healthy model.

AiProviders supports text and strict advisory JSON: summary plus low/medium/high confidence. Ollama reuses OpenaiLlmAgent's endpoint checks and concurrency lock with a bounded output-token override. Existing lead analysis, deterministic scoring and fallback are unchanged. The new service returns failed if no candidate works.

OpenAI Chat Completions and Anthropic Messages have deterministic mock-compatible contracts only. A non-mock paid transport is denied before reading credential contents. There is no paid HTTP client or production-key requirement. OpenAI schema shape follows the [official Chat reference](https://developers.openai.com/api/reference/resources/chat). These contracts do not establish live compatibility for every model.

## Security, accounting and replay

- Existing business-manager authorization governs configuration and generation. Provider, model and task allowlists are checked at selection and before execution.
- New tables store credential IDs, never API keys. Audits contain action, actor, provider and model, without prompt bodies or outputs.
- Input is hashed for replay identity; successful output is encrypted with the existing purpose-bound IntegrationHub cipher. This service does not persist input bodies.
- A business-row lock serializes monthly reservations. Database uniqueness enforces business/request keys. Estimated micro-USD costs for all eligible fallback attempts are reserved before transport.
- Successful replay returns cached output; altered replay is rejected. Failed, denied and reserved keys never execute again automatically.
- Failed attempts retain conservative reservations. Limits count logical requests; audits record attempts. Token usage describes the successful response. No actual billing or price estimate accuracy is claimed.
- Structured validation rejects extra keys, tool calls and invalid values. Context and cited knowledge are bounded untrusted data. There is no tool executor, follow-up dispatcher or sending gateway. Prompt wording alone cannot guarantee factual accuracy; output stays advisory.

## Verification

Only isolated Docker database dfs1b_checks was migrated. Synthetic fixture transactions roll back. No live model API was called.

Commands in the existing isolated runner:
- bundle exec rails runner spec/ai_management_docker_check.rb
- RECOVERY_CHECK=ollama_lead bundle exec rails runner spec/recovery_ollama_replay.rb
- RECOVERY_CHECK=live_operations bundle exec rails runner spec/recovery_ollama_replay.rb
- bundle exec rails runner spec/outreach_docker_check.rb

The focused check covers structured validation, intercepted local-agent HTTP and token bounds, business isolation, unknown models, invalid outputs, exact/altered replay, fallback, missing credentials, task permissions, Anthropic text, disabled providers, request/budget exhaustion, paid-transport denial, encrypted output, denial audit and zero outbound jobs.

Ollama regression passed concurrent-inference rejection, both business classifications and rejection of invented budgets/drafts. Live-operations regression passed synthetic lead replay, mocked alerts, both reminder channels once, cancellation and rollback preserving owner records. These results are simulated, not live delivery.

The focused runner passed eight assertion groups. Outreach regression passed five groups covering uncertain SMTP without automatic resend, Telegram handoff once, takeover cancellation, approved simulated delivery once, consent/opt-out/isolation and authenticated simulated inbound replay. No full-suite or browser rerun was performed because this phase adds backend services only.

## Usage and limitations

Construct LeadIntelligence::AiManagement with actor and business; call configure! for policy, profile! for profiles, then generate! with a stable key and permitted task. Keep production calls outside an enclosing transaction so reservations commit before inference. No UI, scheduler or discovery caller is switched to this service.

No policies/profiles were seeded in the operational database. Operators must apply the reviewed migration and explicitly configure profiles before adoption. Migration verification used the isolated database only.

A crashed request remains reserved and cannot automatically call again. Automated reconciliation, policy UI, suggestion retention, request-level audit correlation and billing reconciliation remain future work. Paid transport requires separate review of model compatibility, spending authorization, pricing, secret custody and replay recovery.

Future Academy retrieval may supply citation/text knowledge context. Retrieval authorization and content approval belong in a future business-scoped service. No Academy or duplicate knowledge store was built.

No frontend redesign, live email connection, autonomous sending, deployment or Phase 3E work occurred. Review this commit before authorizing the next phase.
