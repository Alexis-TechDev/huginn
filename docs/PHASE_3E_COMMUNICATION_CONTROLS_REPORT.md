# Phase 3E — Communication authorization and delivery controls

Date: 2026-12-02. Reviewed baseline: 294bbfcc4524016881e1586a4fbec3766305c90c.

## Implemented authority

CommunicationGateway is the centralized DFS prospect-delivery boundary. Existing business owner/admin memberships authorize proposal, revision, approval, cancellation, configuration, dispatch and reconciliation. A global administrator can operate the global emergency stop. Policies default disabled/stopped; the migration initializes the global stop to true. Only email envelope semantics and an explicitly supplied MockDelivery instance are supported.

Policies can describe manual, semi_autonomous or bounded_autonomous intent. Both service validation and a database constraint prevent enabling either non-manual mode. A channel allowlist defaults to email. No live delivery adapter, provider credential reference, network request or sending tool is present in the gateway.

Five additive tables store global stop, business policy, encrypted message intents, transactional outbox and metadata-only audits. Existing CRM leads, memberships, consent evidence and conversation entries remain authoritative.

## Exact approval and delivery protocol

1. An authorized manager proposes an operation key and complete envelope: recipient, channel, subject, content and ordered attachment descriptors (name, inert reference, SHA-256). The business/key pair is unique. Exact replay returns the same intent; altered reuse fails.
2. Explicit approval supplies the current digest and revision. Approval, reviewer identity, timestamp, pending outbox row and audit commit together. Each intent/revision has one outbox row.
3. Revision cancels pending approval/outbox state and increments the revision. Canceled content can be explicitly reviewed again as a new revision. Succeeded or uncertain messages cannot be silently revised and resent.
4. Dispatch requires an authorized actor and the exact mock adapter class. Default dispatch returns disabled without reading credentials. Dispatch refuses an enclosing transaction: its claimed status and attempt count must commit before transport.
5. The dispatcher locks global stop, policy and lead, then rechecks active reviewer permissions, approval/digest/revision, business and owner, active lead owner membership, allowed channel, independent invitation evidence, exact recipient, suppression, takeover and emergency stops.
6. One mock receipt is recorded on success. Timeouts become uncertain. A process interruption after claiming remains claimed; replay never invokes transport again. A manager can record a reviewed mock receipt as succeeded or canceled. Reconciliation never requeues.
7. Relevant lead changes cancel pending intents. Opt-out also cancels pending intents for other leads in the same business with the same supplied email. System-triggered cancellations have a null actor and a fixed reason; user actions use the current reviewer where available. No private content is included in audits.

Locks give dispatch a defined ordering against stop and lead-state changes. They cannot recall an already accepted message. The implementation intentionally holds locks through the short mock call; a future real provider requires a separately reviewed bounded transport/locking design.

## Existing-path integration

- The current CRM approval form now displays email recipient, subject and absence of attachments, and posts an exact-envelope digest. A stale envelope is rejected transactionally. This is a small safety addition, not a redesign.
- ApprovedEmail creates and approves the bound intent. Its send action requires an authenticated reviewer and a matching current gateway intent; old body-only approval cannot send.
- ApprovedEmailJob delegates bound entries to the gateway. Legacy unbound jobs are denied. No default transport is configured.
- QualificationReplyJob and the old automated-mode transition cannot dispatch or queue autonomous replies in this phase.
- LeadIntelligenceMailer.approved_reply fails closed, preventing a direct SMTP bypass.
- Generic Huginn EmailAgent and EmailDigestAgent pass their owner identity to SystemMailer. The shared guard permits active-owner notifications only, rejecting arbitrary prospect recipient configuration. Existing custom external-recipient email agents will therefore need an approved future gateway adapter.
- Internal lead alerts, reviewer reminders, handoff Telegram notifications and authentication mail remain separate internal functions. Their transports were not enabled or reconfigured.

AI management has no sending tools or gateway invocation. Sellbird's reviewed offline service retains no mail credentials or external network. No new HTTP send/approval API or AI tool registration was added. Trusted Ruby code, database administrators and administrators configuring arbitrary Huginn HTTP/social agents are not an OS sandbox: review egress and capability allowlists before ever exposing general-purpose agents to autonomous AI. This report does not claim host-wide network enforcement.

## Test evidence

The migration ran only in dfs1b_checks. No original or operational database was migrated. The focused fixture creates its own manager, lead and messages. A second Rails process verifies persisted claim recovery and removes those synthetic records. The runner refuses an unrelated database or preconfigured communication policies.

Final focused run: **30 assertion groups passed**, followed by **3 restart/reconciliation/cleanup groups**. Coverage includes:
- Atomic rollback when approval audit persistence fails.
- Duplicate and altered requests, cross-business denial and non-manual mode denial.
- AI-supplied approval fields rejected; arbitrary/default delivery adapters disabled.
- Attachment revision invalidation and exact-envelope checks.
- Three concurrent database sessions producing exactly one mock receipt.
- Replay and timeout suppression.
- Independent final checks for suppressed recipients, takeover, revoked consent, changed ownership, channel permission and reviewer membership.
- Global/business stops and cancellation on opt-out.
- Legacy job/mailer bypass denial and generic mailer owner-only guard.
- Existing UI service bridge, explicit reapproval and HTTP-rendered review identity.
- HTTP stale-envelope rejection, interrupted dispatch and no live mail/automatic replies.

Relevant regressions passed:
- outreach_docker_check.rb: 4 groups, preserving consent, source traceability, handoff, isolation, opt-out, internal mocked Telegram and inbound replay; historical live-SMTP/automatic expectations were replaced with required Phase 3E denial assertions. Mock receipt and uncertainty tests now live in the focused gateway runner.
- follow_up_docker_check.rb: bounded preconnection retry, ambiguous delivery suppression, due/reschedule routing and heartbeat.
- mailbox_ingestion_docker_check.rb: 10 groups covering read-only identity, quarantine, isolation, replay, encryption and retention.
- ai_management_docker_check.rb: 8 groups, including mock-only paid-provider denial and existing local-agent HTTP interception.

Reproduction in the existing isolated runner, with its existing test key:
    bundle exec rails runner spec/communication_gateway_docker_check.rb
    COMM_RECOVER=true bundle exec rails runner spec/communication_gateway_docker_check.rb
    bundle exec rails runner spec/outreach_docker_check.rb
    bundle exec rails runner spec/follow_up_docker_check.rb
    bundle exec rails runner spec/mailbox_ingestion_docker_check.rb
    bundle exec rails runner spec/ai_management_docker_check.rb

No full upstream suite, visual browser suite, live mailbox, real delivery or paid model was exercised. HTTP Rails integration tested the changed review surface. Expected injected connection refusal/timeouts in reminder tests are successful failure-path assertions, not live delivery failures.

Staged whitespace checks and a scoped redacted secret-pattern check passed. Gitleaks was unavailable locally; no comprehensive automated secret scan is claimed.

## Changed files

- app/services/lead_intelligence/communication_gateway.rb
- db/migrate/20261202000002_create_communication_controls.rb
- app/services/lead_intelligence/approved_email.rb
- app/services/lead_intelligence/outreach.rb
- app/models/lead_intelligence/lead.rb
- app/controllers/lead_intelligence_controller.rb
- app/jobs/approved_email_job.rb
- app/jobs/qualification_reply_job.rb
- app/mailers/lead_intelligence_mailer.rb
- app/mailers/system_mailer.rb
- app/models/agents/email_agent.rb
- app/models/agents/email_digest_agent.rb
- app/views/lead_intelligence/_lead_detail.html.erb
- app/views/lead_intelligence/_conversation.html.erb
- spec/communication_gateway_docker_check.rb
- spec/outreach_docker_check.rb
- docs/DATABASE_SCHEMA.md
- docs/COMMUNICATION_SYSTEM.md
- docs/SECURITY_POLICY.md
- docs/PROJECT_PROGRESS.md
- docs/PHASE_3E_COMMUNICATION_CONTROLS_REPORT.md

## Remaining gates

Review before applying the migration to an operational database. The operational app and data were left untouched; this is not a deployment. Existing unbound approvals require renewed review. Pending gateway intents have no live transport or scheduled outbox poller. Only an explicit synthetic mock dispatch can produce a receipt in this phase.

Future work requires separately approved provider adapters, independently verified real receipts, attachment blob custody/validation, operational retention and encryption-key backup, stop-control UI, queue monitoring and stale-claim reconciliation procedures. Mock receipt reconciliation is not proof of external delivery. Cross-process recovery was tested; database/server failover and load testing were not.

No prospect was contacted, no secret exposed, no paid AI used, and no live mailbox, deployment, frontend redesign or Phase 3F work was initiated.
