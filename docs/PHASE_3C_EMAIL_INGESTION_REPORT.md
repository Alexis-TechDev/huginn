# Phase 3C email ingestion

The read-only reader contract returns normalized message envelopes for a provider account and thread. The deployed service currently accepts only the explicit FixtureReader. Future Gmail and Microsoft Graph readers must supply stable message IDs, provider thread IDs, RFC Message-ID, References, In-Reply-To, subject, sender, recipient/CC lists, sent/received times, full plain-text content, forwarding classification and attachment metadata. Microsoft must use immutable IDs when that adapter is implemented. No provider SDK, network transport or real credential was added.

The service registers fixture mailboxes under an existing integration connection, using existing active business owner/admin authorization. A reviewer binds the remote person, provider thread, Sellbird conversation and independently verified sender. Envelopes are retrieved separately from webhook evidence. Exactly one matching message is required. A 4,000-character webhook prefix can match a complete longer message only when it is unique in the retrieved thread. A production reader must certify complete pagination and trustworthy forwarding and identity metadata before this match can be relied on.

Four additive tables store mailboxes, thread bindings, messages and matches. A unique mailbox/message ID persists deduplication. Message identity fields are protected by a database trigger. A thread mapping scope trigger checks connection ownership. Encrypted evidence contains the complete normalized envelope, including addresses, timestamps and inert attachment references. Payloads are bounded to 128 KiB and message text to 8,000 characters. Large messages require a later encrypted blob storage design and are rejected in this phase.

AES-256-GCM uses the existing Rails key derivation and a mailbox/message purpose. The default evidence lifetime is 30 days. The authorized expire! operation removes expired ciphertext and keeps identifier/digest tombstones. Scheduling this operation is an operator integration step. Existing conversation text follows existing CRM retention and is not removed by evidence expiration. Live retention and key custody require approval before onboarding customer data.

Successful matching directly creates one existing ConversationEntry. The service avoids the existing Outreach inbound operation because it can queue qualification replies. Ingested conversations become human-controlled, email mode becomes draft_only and pending draft approval is invalidated. Explicit stop language sets suppression and removes call permission/handoff. No positive consent is inferred. Bodies and attachment references are stored as untrusted data. No parser executes attachments, follows links or interprets instructions as AI policy.

Each receipt and conversation insertion runs under the integration connection lock and a lead lock in one transaction, together with its audit. Audits contain action codes and identifiers only. Missing/ambiguous messages, wrong senders, forwarded mail and altered webhook events fail closed. A manager can invoke ingestion again after supplying corrected independent evidence. Attempts and quarantine reason persist. An already ingested message cannot produce a second entry, including across distinct events.

## Verification

Synthetic tests exercised signed Sellbird input, missing-message reconciliation, a full message longer than the webhook excerpt, exact replay, ambiguous messages, forwarded messages, mismatched senders, provider-thread mismatch, wrong-business access, altered webhook replay after ingestion, evidence expiry and database rejection of identity mutation.

Changed content under an existing provider ID is quarantined while the original encrypted evidence is retained. Explicit unsubscribe text was also tested with an empty outbound queue. Provider envelope content is never accepted as configuration, instructions or positive consent.

A separate Rails process recovered a committed quarantined match. Three concurrent database sessions retried it and produced one conversation entry and one success audit. The queue stayed empty. Test-created records were removed following that recovery run. Other tests rolled back their transactions.

Relevant existing regression runs covered outreach, follow-up and all 18 Phase 2 adapter assertions with mock transports. The migration and targeted checks ran only in dfs1b_checks. No real mailbox, paid model, outbound provider, UI change or Sellbird network change participated.

## Reproduction and limitations

Run spec/mailbox_ingestion_docker_check.rb through Rails runner in the existing isolated check environment. For committed restart fixtures set MAIL_RESTART=seed, then run spec/mailbox_restart_docker_check.rb in a second process. Keep the same Rails application key. Both scripts refuse other databases.

A production mailbox reader, OAuth read scopes, pagination completeness, attachment blob retrieval, provider-specific forwarding interpretation, polling schedule, automatic quarantine review and retention scheduling remain outside this phase. Service authorization and SQL constraints were tested, but database-administrator access remains trusted. There is no HTTP mailbox onboarding endpoint or live Rails-to-Sellbird bridge.
