# Phase 3B · Sellbird service isolation

## What runs

Each business gets its own offline Sellbird v0.5.0 storage service. This profile uses upstream `StateManager.init_db`, `get_outbox` and `add_outbox_item` against an independent SQLite volume. A local relay exposes health, inspection of the latest 50 pending proposals, and submission of a subject and body for a supplied opaque reference. Proposals always have an empty recipient, an empty send time and the upstream status `pending_review`. A repeated reference cannot create a second proposal. These local proposals have no standing as Rails approvals or communication history.

The runtime deliberately omits the upstream dashboard, MCP server, model runtimes, mail integrations, agents, heartbeat, discovery and extensions supplied by third parties. Consequently there is no native send path, approval API, autopilot process, follow-up timer or arbitrary MCP proxy available to either workspace. Proposal content comes from the caller. This phase does not run an AI drafting model.

## Reproducing the image and checks

The reviewed upstream input is commit `8c743f1c475f61f7b2c04e50501cf6938a126ed6`. The build reads specific Git blobs at that SHA, independent of the upstream checkout's working tree. The Docker base is the digest-pinned official Python 3.12 slim Bookworm image; the target is Linux amd64. Six runtime wheels, including transitive dependencies, are version- and SHA-256-locked. The build uses a sorted file allowlist and fixed source epoch. The pip installation step runs offline, checks hashes and runs `pip check`. No host home directory, provider configuration, credentials or upstream install script enters the build context.

From V2 on Windows, with the official upstream clone in the sibling evaluation folder:

```powershell
$env:DOCKER_CONTEXT = 'desktop-linux'
python ops/sellbird/build.py ../sellbird-phase2-sandbox
python -B ops/sellbird/verify.py
```

The first command downloads only the locked wheels when needed. Use `--wheel-dir <directory>` to supply a pre-fetched wheelhouse; the same hash checks apply. A cold build also needs the pinned base image. The verification command creates a randomly named, disposable Compose project. It removes only that project's containers and volumes on exit. The reusable standalone configuration is `ops/sellbird/compose.yml`. Both business capabilities default to disabled. The test explicitly opts each workspace in with its own environment setting. Existing DFS Compose configuration and Rails credentials are independent.

## Boundaries

| Boundary | Implementation |
|---|---|
| Network and IPC | Docker `network_mode: none`, no published ports, no shared socket and no Docker socket. The relay listens only on an owner-private Unix socket inside each container's tmpfs. Health exercises authenticated IPC and a real SQLite read. |
| Identity | DevForge uses UID/GID 20001; Properties uses 20002. The volume stores the assigned business name, random 256-bit relay bearer credential and a separate 256-bit HMAC signing key in an owner-only private directory. Startup validates the business identity. A signed local proposal receipt binds the workspace, reference, upstream proposal ID and exact text. It is outside the Rails webhook signature format. |
| Permissions | Both containers run non-root with a read-only root filesystem, all Linux capabilities dropped, no-new-privileges, and limits on processes, memory, CPU and tmpfs. Each has one writable persistent volume. The runtime has no mailbox or Rails credentials, writable host mounts or host login directories. |
| Authority | Rails/PostgreSQL keeps CRM, consent, suppression, approval, communication history and human takeover. Huginn keeps its schedules and discovery. There is no path from either isolation namespace to Rails, PostgreSQL or an SMTP service, and there is no relay from these containers into the Rails gateway. Docker administrators remain trusted. |

## Verification evidence

| Exercise | Observed result |
|---|---|
| Rebuild | Two uncached Linux amd64 builds on Docker Desktop produced the same manifest digest, `sha256:4acd1c04155f20cd15d33e07d20287c3a8ce225ce286536ba570b39efdc06fd9`. The exporter normalizes timestamps and the wheelhouse is validated before every build. Cross-host reproducibility was not tested. |
| Startup and authorization | Both Docker health checks passed. Properties rejected inspection while disabled. After enabling it, the DevForge bearer still could not list its drafts. A wrong bearer failed in DevForge. |
| Native storage and proposals | The same synthetic reference stored a distinct signed pending proposal in each workspace. The harness verified each HMAC, duplicate rejection and rejection of a caller-supplied recipient. Native SQLite queries confirmed zero addressed or approved Outbox rows. |
| Sending and MCP | The relay rejected send, approval, autopilot and MCP tool calls in both workspaces. Runtime module checks confirmed the native mail integrations, agent package, heartbeat, dashboard and MCP server were absent. A TCP connect to the documentation-only address 192.0.2.1 on port 25 failed locally with ENETUNREACH. This checked routing without attempting delivery to a real mail host. |
| Isolation and restart | Docker inspection confirmed distinct volumes, no host or socket mounts, no ports, network mode none, dropped capabilities, no privilege escalation and limits. In-container checks found only loopback and no routing entries. DevForge was killed with SIGKILL. Properties answered immediately after the kill. On startup each workspace returned exactly its own pending draft. Network and storage checks passed again. |
| Shutdown | SIGTERM stopped both healthy services with exit code 0. The harness removed its disposable containers and volumes. No application or database container from the original installation participated. |
| Rails regression boundary | The existing Phase 2 adapter passed **18 checks**. Phase 3A signed intake, authority, concurrency and recovery passed **16 checks** in two Rails processes in the isolated checks database. No production Rails code or schema changed. |

The first Compose run exposed a YAML quoting error in tmpfs options. An early health probe also imported the full model stack, and a three-second IPC timeout expired under Docker Desktop load. The final profile uses a lightweight client, a startup grace period and a bounded 30-second client timeout. The complete two-workspace acceptance run passed with those changes.

The separate Rails browser fixture continued running. An initial sign-in HTTP probe during the exercise exceeded 30 seconds. A direct loopback GET after shutdown returned HTTP 200. The check establishes post-test availability only.

## Licensing and release limits

The image carries the upstream LICENSE and NOTICE, including the earlier MIT attribution. The pinned package declares AGPL-3.0-only. Before conveying an image, review the corresponding-source and notice obligations for the distributed work, the relay and its build materials, and preserve third-party license notices. Before offering a modified service to remote users, determine the applicable section 13 source offer and make the matching source available. The upstream link alone does not document our local build or additions. No distribution or remote service rollout forms part of this test. [Pinned upstream notice](https://github.com/ethanplusai/sellbird/blob/8c743f1c475f61f7b2c04e50501cf6938a126ed6/NOTICE) · [License text](https://github.com/ethanplusai/sellbird/blob/8c743f1c475f61f7b2c04e50501cf6938a126ed6/LICENSE).

The local keys and SQLite data rely on volume and Docker-host protection. Key rotation, encrypted backups, retention, resource quotas for persistent proposal data, image signing and vulnerability review remain operational work before customer data is admitted. Docker host compromise is outside the tested boundary. No real mailbox, provider, outbound delivery or live Rails bridge was exercised.
