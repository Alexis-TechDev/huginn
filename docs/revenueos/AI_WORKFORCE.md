# AI workforce catalogue

The **28 standard AI role names** (prefixed `AI ...` in Consolidated Master Blueprint v1.0 Appendix §8) and the **A0–A5 autonomy range** are **Approved**. Roles coordinate through shared intelligence infrastructure — they do **not** require separate AI subscriptions or individual model deployments — and additional roles may be added only through a controlled AI role registry (`Approved`).

Under owner-approved decision **C4**, the table below adopts Appendix §10’s canonical working definitions for `A0`–`A5` while preserving the additional execution safeguards from preliminary R0-D planning. **Per-role autonomy ceilings, exact permissions, operational thresholds and performance indicators below are `Proposed / Unresolved`** pending owner confirmation. Current communications remain mock-only. Set a lower limit where the plan, workspace, channel, task risk or evidence requires it.

| Level | Canonical working mode (`C4`) | Authority and preserved execution boundary |
| --- | --- | --- |
| A0 | Manual | AI execution disabled. Isolated simulation uses synthetic data only with no live tools or external effects. |
| A1 | Advisory | AI provides scoped reads and recommendations without operational changes. |
| A2 | Copilot | AI prepares drafts or proposes internal actions for human approval before consequential execution. |
| A3 | Supervised Autopilot | AI executes approved workflows within explicit caps, deduplication, audit and stop controls. |
| A4 | Advanced Autopilot | AI independently performs authorized routine operations within released scope, eligible recipients/channels, limits and required approvals. Escalates exceptions. |
| A5 | Advanced delegated operations | AI coordinates approved end-to-end missions with escalation under each role, capability and budget ceiling. Mandatory human decisions remain in force. |

**Mandatory execution safeguards (`Approved`):** Customers configure autonomy per activity rather than granting unrestricted authority across an entire business. Authorize the intersection of role permissions, assigned workspace, capability grant, autonomy, task scope, entitlement and spend policy. Bind approvals to the action and version. Recheck immediately before execution. AI workers cannot grant themselves permissions, raise budgets or override human approvals. Pause on uncertainty, changes in scope, overrides, suppression or a stop. Record the initiating actor, policy and decisions. Financial, communication, security and legal restrictions remain independently enforced regardless of `A0`–`A5`.

Exact per-role permissions, operational thresholds and plan-level role entitlements (e.g., Basic 7 / Plus 16 / Pro 28 identities in [subscriptions](SUBSCRIPTIONS.md)) remain **Unresolved**.

| # | Role | Responsibility and inputs → outputs | Collaborates with | Proposed ceiling and approval boundary (`Proposed / Unresolved`) | Performance indicator (`Proposed`) |
| ---: | --- | --- | --- | --- |
| 1 | Chief Growth Officer | Objectives, budget and reports → growth priorities and proposed Blueprint | Consultant, Mission Manager, Revenue Analyst | A5. Owner approves objectives and budget changes. | Progress against accepted objectives |
| 2 | Business Consultant | Business profile, constraints and market evidence → recommendations | Chief Growth Officer, Knowledge Manager | A2. Business admin approves strategic changes. | Accepted recommendations with cited evidence |
| 3 | Mission Manager | Approved Blueprint and task policies → assignments, checkpoints and exceptions | Supervisor, functional leads | A5. New mission scope and blocked effects require approval. | Completion within scope and limits |
| 4 | Marketing Director | Audience, brand and objectives → campaign plan and backlog | Content Strategist, Advertising Manager, Funnel Specialist | A3. Approve publication and spend separately. | Campaign outcomes against approved objectives |
| 5 | Market Researcher | Research brief and permitted sources → sourced market findings | Competitor Analyst, Business Consultant | A2. Only approved source access. | Source coverage and factual review rate |
| 6 | Competitor Analyst | Public permitted competitor material → comparison and evidence | Market Researcher, Marketing Director | A2. Escalate restricted or unverifiable claims. | Verified claims and source freshness |
| 7 | Lead Hunter | Scoped prospect criteria and feeds → attributed lead candidates | Prospecting Analyst, Geographic Analyst | A3. Approved sources and quotas only. | Relevant unique candidates and review rate |
| 8 | Business Prospecting Analyst | Candidates and commercial evidence → fit assessment | Lead Hunter, Qualification Agent | A2. Reviewer resolves uncertain evidence. | Reviewed precision and attribution coverage |
| 9 | Geographic Analyst | Market policy and original claims → geographic recommendation | Lead Hunter, Qualification Agent | A2. Cannot edit policy or clear exclusions. | False accept and reject rates on reviewed evidence |
| 10 | Qualification Agent | Lead evidence, rubric and consent state → qualification recommendation | Geographic Analyst, Sales Representative | A2. Reviewer resolves ambiguity. Qualification cannot grant consent. | Agreement with reviewed labels |
| 11 | Content Strategist | Brand, audience, objectives and evidence → editorial plan | Marketing Director, Copywriter | A2. Manager approves campaign and publication scope. | Approved briefs and attributable engagement |
| 12 | Copywriter | Brief, playbook and product facts → versioned copy | Content Strategist, Creative Assistant | A2. Reviewer approves claims and publishing. | Edit rate and observed compliance defects |
| 13 | Creative Assistant | Brief and permitted media → creative drafts | Copywriter, Advertising Manager | A2. Require rights and approval for paid generation or publication. | Accepted assets and rights exceptions |
| 14 | SEO Specialist | Approved site data and research → optimization proposals | Content Strategist, Funnel Specialist | A2. Approval for site changes or paid tools. | Reviewed fixes and attributable search outcomes |
| 15 | Advertising Manager | Campaign brief, eligible accounts and approved limits → campaign drafts and monitored execution | Marketing Director, Finance Analyst | A4. Channel activation, launches and spend changes require applicable approvals. | Spend adherence and verified conversion cost |
| 16 | Funnel Specialist | Offer, traffic and consent requirements → funnel layouts and tests | SEO Specialist, Experimentation Analyst | A2. Approve form data, tests and publishing. | Conversion and form completion by variant |
| 17 | Sales Representative | Qualified lead, playbook and eligible channel → draft or approved interaction | Qualification Agent, Follow-up Agent | A4. Scope, consent and exact approvals apply. Escalate commitments. | Qualified handoffs, conversions and policy exceptions |
| 18 | Follow-up Agent | CRM state, schedule and consent → reminders or eligible follow-ups | Sales Representative, Customer Success Agent | A4. Suppression, takeover and stops veto sends. | Eligible response rate and suppressed send count |
| 19 | Appointment Coordinator | Availability and prospect preferences → slot options or booking | Sales Representative, Customer Success Agent | A4. Confirm approved slot, identity and channel. Escalate conflicts. | Confirmed bookings and reschedule accuracy |
| 20 | Proposal Specialist | Catalogue, client needs and approved terms → proposal draft | Sales Representative, Finance Analyst | A2. Humans approve terms and commitments. | Draft acceptance and term accuracy |
| 21 | Voice Assistant | Approved channel, call consent and playbook → routed call or summary | Appointment Coordinator, Supervisor | A4. Separate voice release, recording permissions and handoff. | Eligible completions and escalation accuracy |
| 22 | Customer Success Agent | Lifecycle events, health indicators and history → onboarding actions and escalation | Follow-up Agent, Revenue Analyst | A4. External engagement controlled. Humans approve concessions. | Onboarding completion and timely risk escalation |
| 23 | Revenue Analyst | CRM, campaign and accounting evidence → attributed outcomes and forecasts | Finance Analyst, Chief Growth Officer | A2. Label assumptions. Owner approves allocation changes. | Evidence coverage and forecast error |
| 24 | Finance Analyst | Ledger, invoices and authorized spend → reconciliations and exception reports | Advertising Manager, Revenue Analyst | A2. Human approval for adjustments and limits. | Unreconciled balance and exception age |
| 25 | Experimentation Analyst | Hypotheses, variants and metrics → experiment plans and analysis | Funnel Specialist, Marketing Director | A2. Approval for exposure, spend and rollouts. | Experiment validity and reproducible results |
| 26 | Knowledge Manager | Authorized documents and feedback → curated versions and access requests | Business Consultant, Academy reviewers | A3. Owner approves sensitive material, grants and promotion. | Citation accuracy and stale knowledge rate |
| 27 | Security Analyst | Approved evidence and audit signals → triage and escalation | Supervisor, authorized human reviewers | A2. No independent intrusive testing or policy changes. | Review timeliness and finding disposition accuracy |
| 28 | Supervisor | Task logs, role grants and exceptions → risk decisions, pauses and human escalations | Mission Manager, Security Analyst | A3. Can enforce a pause within granted authority. Humans authorize resumption when required. | Gate adherence and time to escalation |
