---
title: "Security readiness and shared responsibility"
description: "Sentinel product security boundaries, responsibilities for deployment, and limits of assurance."
type: Guide
tags: [security, trust, operations]
status: draft
---

<!-- ndx-ste-mode: description -->

# Security readiness and shared responsibility

Sentinel and NDX develop evidence for future ISO/IEC 27001 and SOC 2 assurance.
This guide does not claim ISO/IEC 27001 certification or SOC 2 attestation for Sentinel or NDX.
Security programme v0.1 is not complete.
This guide is not the release bar.
Product tests contribute evidence.
Assurance also needs controls across the organisation and an independent assessment.

## Deployment boundary

One harness instance administers one Sentinel Runtime Environment (SRE).
Kit namespaces do not provide separate customer tenants.
Shared administrators, Docker access, database owners, or dashboard credentials can cross the boundary between instances.

For instances that need separation, use distinct OS or service identities.
Use separate SRE directories, credentials, database roles, volumes, and network rules.

For self-hosted Sentinel, the customer owns host hardening, authenticated ingress, TLS, and user access reviews.
The customer also owns backups, restores, monitoring, retention, and trust in installed kits.
NDX owns product engineering and release fixes.
For an NDX-operated service, NDX must operate the corresponding infrastructure controls and retain evidence.
The actual deployment needs evidence of isolation and availability.

## Management and browser access

Keep harness management, the dashboard, and the MCP sidecar behind restricted, authenticated ingress.
Use a production build.
Disable debug authentication.
Provision unique credentials.
Protect all traffic with TLS and make sure that certificates are valid.

The dashboard stores privileged harness credentials and relies on trusted ingress.
It does not provide a general login or role-based access system for end users.

The harness can listen on all interfaces. The dashboard binds `127.0.0.1` only. It has no public bind flag. For remote access, use authenticated ingress or a controlled tunnel that can reach loopback in the dashboard network namespace. A separate container cannot reach this listener through the usual container address.
An empty dashboard whitelist allows all peers.
A production build does not automatically enable TLS or make these listeners private.
Apply explicit firewall rules and authenticated ingress.

The security baseline removes wildcard dashboard CORS and rejects browser mutations from other origins.
WebSocket origins must match the dashboard authority.
Desktop pages navigate to the dashboard origin.
Native actions use the launcher's separately authenticated bridge.

Do not restore wildcard CORS to resolve a deployment problem.
Do not disable browser protections.

MCP defaults to read/validate permissions.
Loopback binding limits reachability but does not authenticate the caller.
In the baseline implementation, all MCP HTTP paths need credentials.
The signing proxy has privileged access.

Restrict the MCP listener.
Configure the smallest necessary risk ceiling.
Limit client permissions for tools, resources, and prompts.
Restrict the signing proxy to trusted local clients.

## Kits and agents

Lua's restricted libraries, module loading within kits, and clean VM lifecycle reduce risk.
Host APIs still provide configured access to the vault, databases, networks, events, and connectors.

Treat installed kits as trusted automation code.
Do not use kit names or AI instructions as a tenant sandbox.
Use external credentials with narrow permissions for connectors.
Review permitted network egress.

Before a target executes, the harness examines each provider batch for tools outside its declared scope.
Model fallback follows the scoped policy.
Dispatch examines the operator pause state.
Retrieved documents, tool results, persistent memory, and skill twins remain untrusted data.
Their instructions cannot grant authority.
These controls do not guarantee resistance to prompt injection or the safety of an allowed action.
Bind high-impact native actions to human approval with `.sentinel/execution-policy.json` and `sentinel approvals runtime|grant|revoke`.
Recovery hooks have independent five-second limits.
Host calls must honour cancellation.
Deployment controls must enforce quotas for running jobs, heap use, and networks.

For workflows with major effects, require explicit human review.
Grant only the necessary permissions.

## Secrets and storage

Vault values use AES-256-GCM with random nonces for each encryption and an Argon2id-derived key.
Some secret names and metadata remain unencrypted.
Exact-value redaction in logs and AI traces adds protection.
It does not cover all encoded, split, short, or unregistered values.

Store connector and provider credentials in the vault.
Protect the master passphrase and recovery material separately.

State encryption is optional. `state.encrypt_db` (`EncryptDB`) defaults to false.
It needs a SQLCipher build with CGO support.
The baseline corrects ignored SQLCipher key parameters.
Before use, it makes sure that the database format and key are correct.
Whether an older database remained plaintext after an encryption request is unknown until assessment.
Portable builds without CGO cannot provide SQLCipher coverage.
The dashboard SQLite store uses the fixed passphrase `sentinel-dashboard-v1`. That key does not replace access controls for the OS, files, or volumes.

Preserve existing database files and backups.
Plan an offline migration with review.
Test the restore and make sure that the restored files have the required encryption.
Do not delete a database to make startup succeed.
Do not disable encryption verification.

Other stores include execution state, traces, kit databases, memory, documents, uploads, caches, and content planes.
SQLite WAL and free pages, backups, snapshots, and Go garbage collection limit secure deletion.

Protect each store and backup according to its data.
Define retention for every store and external provider.
Define credential rotation and revocation.

## Content, backups and evidence

fcms raw HTML is for trusted authored content.
Local development templates do not establish minimum database permissions or isolation between rows in production.
Kit SQL migrations need explicit review and execution.

Separate public content from management origins.
Do not treat arbitrary uploaded Markdown as safe content.
Restrict Graphile/PostgreSQL and WordPress management.
Use unique secrets.
Use separate database roles for bootstrap, migration, and runtime access.

Local SQLite and stdout logs do not provide a tamper-resistant audit store.

Export security events to a restricted, durable logging system.
Synchronise clocks.
Test alerts.
Retain evidence under your policy.
Define recovery objectives.
Keep encrypted offsite backups.
Test restores in an isolated environment, including the encryption keys.

SBOM and provenance workflows and automated scanners support release review.
They do not prove that a release or deployment is secure.
The installed version's release notes and verification determine which security changes apply.
This draft is not evidence of deployment.
The installer needs a checksum verifier.

Use reviewed, versioned releases and kits.
Make sure that release checksums match.

If the repository has private vulnerability reporting, use that facility.
Otherwise, use your established NDX support relationship to arrange a private channel.
Send a minimal reproduction with fake data.
Never publish customer data or credentials.

Related guide: [NDX Trust preparation](/ndx-trust-soc2).


## Offline SQLCipher conversion

The reviewed copy converter preserves fail-closed startup. Follow the
[offline migration runbook](/sqlcipher-offline-migration) and separate
[rollout checklist](/sqlcipher-rollout-checklist). Conversion does not approve
installation. Native CGO/SQLCipher release validation and matching runtime keys
are required. The harness also binds MCP sessions to authenticated
identity and permission profile and extends scoped AI checks to streaming and retries.
Native AI stream callbacks wait for full validation, with 4 MiB and 16,384-chunk
limits. Kit and host APIs still require trusted operators and deployment isolation.

## First-release security cycle: management and file controls

These controls landed in the first-release security cycle and are in the current
harness. Upgrade all participating clients before rollout. They are not a
statement about older releases.

The dashboard accepts a local Host authority (`localhost`, a loopback IP, and the
actual port), rejects foreign browser origins and does not grant CORS access.
Use an authenticated operator tunnel with a local browser URL. An ingress that
connects to dashboard loopback must share or explicitly reach its network namespace
and preserve the supported local authority. Do not publish its port as an unauthenticated
service. Authentication at the ingress and local OS user trust remain operator controls;
the dashboard has no general end-user login/RBAC. Each hosted instance needs separate
credentials, storage and administrative access.

The signing proxy is restricted to loopback and trusted native clients. It rejects
browser Origin headers, cross-site fetch metadata and non-local Host values before
signing or forwarding. A local process can still use its authority: protect the host
and key store. The MCP sidecar retains harness credential verification and SDK
origin/rebinding protection. An unauthenticated sidecar cannot bind publicly.

FS Control uses pinned directory handles for actual reads/writes/deletes. Managed
file connectors carry per-execution grants, including form entry paths; missing
enforcement denies access. Symlink components are refused even when their targets
are inside the root, because they can bypass a more-specific deny. Use ordinary
paths in policies. Reads and writes are capped at 16 MiB. Hardlinks, bind mounts,
host administrators and changes to operator-owned root directories remain host
security responsibilities; FS Control is not a hostile-tenant kernel sandbox.

Servers cap active handlers at 32 and body-bearing handlers at four, with a 32 MiB
request read limit and no unbounded admission queue. Request body read deadlines
are 15 seconds for dashboard, harness and MCP; streaming responses retain no write
timeout. Workflow registration, asynchronous execution and both form entry paths
share a 32-active-execution cap per manager, including recovery. Saturation rejects
work before creating a job. Accepted asynchronous jobs retain their existing execution
lifetime rather than being canceled when an HTTP request ends. These are engineering
bounds, not a distributed user quota or complete network denial-of-service protection.
Enforce connection/rate limits and OS resource budgets at deployment ingress too.


## First-release security cycle: metadata and native HTTP

Flow inspection has no execution host APIs. Keep metadata and top-level declarations
free of network, files, secrets and model calls; perform work in execution hooks.
Inspection uses a 100 ms evaluation budget, a 1 MiB regular source-file limit inside
the SRE and the shared manager admission limit. Host-dependent or invalid metadata
falls back to a default manifest. Source symlinks and named pipes are refused.

Native `sn.http.*` and the HTTP connector now inherit the Lua deadline and
cancellation. Their timeout is capped at 30 seconds and responses at 16 MiB. Supply
credentials in headers, not URL userinfo; URL fragments are rejected. HTTP connector
logs retain only the target origin and fixed error classes, not private URL paths
or query values.

The developing agent authority mechanism keeps model observation restricted across
an execution and its delegated children, including actions after plain model output.
When authority is bound, filesystem and native HTTP effects consult those grants.
Restricted HTTP requests refuse redirects, private/loopback destinations and common
address-translation ranges; they pin checked public DNS answers and inherit neither
proxy settings nor a cookie jar. Custom network routing still requires deployment
egress controls. Private-service automation remains an operator responsibility.

The harness initializes an approval runtime and binds private
execution identity before registration, asynchronous execution and both form entry
paths. MCP-started flows begin with agent restrictions. Model calls during trigger
registration are refused before the provider. Remaining SQL resource identity,
credential audience, persistent code and final end-to-end assurance work is open;
this is not a release approval or a complete security boundary claim.

Events accept bounded JSON data, reject cycles and unsupported values, and give each
subscriber a frozen copy. The bus reserves an entire batch before creating dispatch
goroutines, with 64 active dispatches and no partial dispatch on saturation. This is
separate from the 32 active workflow limit. Split larger fanout deliberately and
handle `EVENT.BUSY`. Tool argument batches validate before any callback; native Lua
results reject unbounded or cyclic values.


Native sleep and PostgreSQL calls preserve the Lua deadline and cancellation.
SMTP sends are capped at 30 seconds, or the earlier caller deadline, with a 1 MiB
message limit and 100 recipients. Use bare email addresses and a single-line
subject. Provide both `username` and `password`, or neither; configured credentials
require verified STARTTLS with TLS 1.2 or newer. Never disable certificate checking
to make authentication succeed. Plain unauthenticated relay traffic still requires
an appropriately protected deployment network. Server acceptance of DATA does not
prove inbox delivery; reconcile uncertain results before retrying.

When agent authority is bound, SMTP needs a complete `connector.smtp` grant before
dialing and uses checked public destinations. An isolated network-namespace test
covers an authorized send and denied recipient mutation. This does not establish
real relay configuration, live delivery or operational confidentiality.


## First-release security cycle: execution policy and operator approval

An optional owner-managed `.sentinel/execution-policy.json` is read at startup.
Keep it a regular file, at most 1 MiB, writable only by the owner on Unix. Invalid,
unreadable, duplicate-key or unknown-field policies prevent startup. Policy changes
require a controlled restart. Without this file, ordinary trusted operator flows
retain their existing permissions; model-derived actions and MCP-started flows have
no native grants by default. One harness still administers one trusted-operator SRE.

Profiles may restrict canonical SRE-relative flow paths and authenticated actor IDs.
Exact operation grants explicitly select `automatic` or `required` approval, with
argument constraints or an explicit any-arguments choice. Actor, flow and ancestor
grants intersect. Model observation permanently narrows an execution origin,
including cached handles, parents and siblings. Generic native operations without
a matching restricted grant deny. Broad automatic grants need careful review;
persistent code and control-plane effects remain under assessment.

A required native action waits up to five minutes, or the earlier synchronous
caller deadline, for a local operator's exact approval. Use `sentinel approvals
runtime`, `sentinel approvals grant` and `sentinel approvals revoke` against the existing
instance state and key configuration. Review the complete action file, canonical
source, authenticated actor and execution ID before granting. Tickets are single
use and bind the runtime, actor, execution, source digest, operation, arguments and
handle acquisition. An unrelated ticket cannot release the action. Restart
invalidates outstanding tickets. Storage, audit or clock failure denies dispatch.
The CLI provides no remote approval mode or automatic database initialization.

Native HTTP starts its bounded network timer after approval; total work still
inherits its caller deadline. Asynchronous root jobs retain their independent
workflow lifetime. Delegation is limited to depth 16 and 2,048 descendant attempts
per origin, shared across children; failed dispatch does not refund attempts.
Rejected delegation creates no workflow execution record. Event fanout and the
32-active-workflow limit apply separately.

Ordinary large or binary operator arguments may be explicitly omitted from general
audit records. Such an omission is never an approvable restricted-agent action.
Audit records avoid raw action payloads; retain private action files under operator
access controls. Native callback regions cannot call a model, and restricted
native callback-bearing arguments are currently unsupported. The final agent
scenario suite and remaining persistent-effect boundaries still need proof.


Native SQLite execution, queries, transactions and schema inspection now inherit
the Lua caller's cancellation with a 30-second ceiling. Cancellation before a call
prevents database acquisition; cancellation during a transaction rolls back its
uncommitted writes. Schema names are single portable database labels, not paths;
quoted SQL identifiers are escaped. These checks do not make arbitrary SQL a kit
isolation boundary. Do not grant unrestricted raw SQL to an agent as a substitute
for reviewed operations and database permissions; backend/file-access review remains
open after the first-release security cycle.


## First-release security cycle: MCP credential audiences

Credentials listed in `mcp.clients` are MCP-only by default. Use separate bearer
credentials or signing keys for agents and operators. An agent credential cannot
use the ordinary harness API, keyhole access, or its WebSocket/SSE authentication
path to obtain owner authority outside the MCP tool filters. The same credential
continues to authenticate on the MCP sidecar, where its tool/resource/prompt ACL
applies. Public content and independently authenticated webhooks have their own
boundaries; do not reuse agent credentials for those services.

Setting a client's `allow_harness_api` to `true` explicitly retains ordinary owner
API access. Only use that setting for an actual operator credential: its MCP tool
filters cannot constrain its authority on the ordinary API. Existing credentials
not listed as MCP clients retain ordinary owner behavior.

When the MCP client list is nonempty, every MCP caller must match exactly one
configured identity. Unknown, mismatched or duplicate identities deny access to
tools, resources, prompts and sessions; they do not inherit the server ceiling.
Duplicate or unresolved credential configurations prevent harness startup. Map a
bearer client to an existing API token, or an Ed25519 client to its registered
public-key filename stem.

Audience bindings are startup snapshots. Configure changes through a controlled
restart. If named Ed25519 MCP clients are configured, live public-key reload is
refused: rotate or revoke the key and restart the harness as one operator-controlled
change. Merely replacing a key file does not update the running verifier. Keep
control of the separate operator credential and the service restart procedure.
No customer installation or running service is changed automatically by this work.


## First-release security cycle: persistent executable changes

A restricted execution must have both an applicable filesystem grant and a
single-use exact approval before it writes, appends to or deletes executable
workflow/script files, migration SQL, kit manifests, Docker configuration,
environment files, or files under skill/twin instruction directories. An
`automatic` grant alone does not approve these changes. The ticket binds the
actual operation, path, content and append mode. Ordinary data-file grants retain
their configured behavior, as do ordinary trusted operator flows.

This protection applies at the native workspace confinement and FS Control layer used by `sn.fs.*` and the
file connector. It does not cover every persistent source API,
MCP administrative action or operating-system file link. Continue to restrict
those boundaries separately. A model request is refused while an action admitted
before model observation is still in progress in the same origin; retry only after
the action has completed and its result has been reconciled. Failed audit
completion reports an unknown outcome that must be reconciled before retrying.

PostgreSQL transaction callbacks also run under the transaction deadline; the
previous Lua context is restored afterward. Test evidence for that callback uses
an isolated Lua VM and a transaction double, not a live PostgreSQL server.


## First-release security cycle: agent usage budgets

Managed model calls retain budget policies for their source aliases and delegated
ancestors. Until the usage ledger records delegation ancestry, each applicable
managed limit is checked against the whole project's recorded usage. This is
conservative: another workflow in the project can cause an agent's limit to be
reached sooner than its own usage alone would suggest. Standalone unmanaged clients
retain their existing scope behavior.

Concurrent requests reserve their estimated input and request slots before the
provider is called. Overlapping requests can temporarily be counted conservatively
until all complete. A failed attempt, including one stopped after reservation, consumes a request
slot and is marked as a failed attempt with unknown price; the ledger does not
invent billed tokens.
If a successful call returns inconsistent usage, reports no usage despite a
nonzero input estimate, or its accounting record cannot be saved, later model
requests are blocked in that process. Reconcile the
provider call and accounting before an operator-controlled restart. The provider
may already have performed the request when an accounting error is reported.

Input estimates are approximate and do not include tool schemas; non-text embedding
parts receive only a minimum reservation because provider token costs vary. Provider
output, charges on errors, process crashes
and separate instances can exceed locally observed usage. These controls are not a
hard monetary spending limit; use the provider and deployment controls appropriate
to the service as well.

## First-release security cycle: raw database access

Restricted `sn.db` SQLite query and execution operations, and PostgreSQL handle
query and execution operations, require an applicable grant and a separate,
single-use exact approval, even when the grant is automatic. The approval binds
the SQL arguments to the actual configured SQLite database path or PostgreSQL
pool configuration and its handle acquisition. Restricted callback-based database
transactions remain unsupported. Restricted schema inspection is limited to the
current kit; trusted operator behavior is unchanged.

Review the complete private action file before approval and protect it as sensitive:
SQL and parameters can contain credentials or customer data. General audit entries
do not contain the raw action. An approved SQL statement can itself access other
resources where database or operating-system permissions allow it; approval does
not turn SQLite into a cross-kit isolation boundary. PostgreSQL pool identity is a
configuration binding, not proof of the physical server identity or role privileges.
Use appropriately restricted database roles, filesystem permissions and deployment
controls. Preparing exact PostgreSQL action files from pool configuration still
needs a supported operator workflow before this feature is release-ready.
