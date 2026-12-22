---
title: "NDX-IP mesh operations"
description: "Configure and run the sovereign post-quantum NDX-IP mesh operations plane in NDX Sentinel."
type: Guide
tags: [mesh, ndx-ip, security, operations, post-quantum]
status: draft
---

<!-- ndx-ste-mode: description -->

# NDX-IP mesh operations

NDX Sentinel integrates the IP-only profile of the NDX Protocol (`github.com/ndx-au/ndx-ip`) to connect multiple instances over a private operations plane.
The mesh stays disabled by default and requires explicit opt-in configuration.

Each participating NDX Sentinel instance runs a pure-Go userspace IPv6 ULA WireGuard overlay inside `cmd/sentinel`.
The overlay binds a dedicated HTTP/2 operations listener (`/ops/v1/*`) that stays separate from application ingress.
No public TCP port exposes mesh operations.
The binary compiles with `CGO_ENABLED=0` across Linux, OpenBSD, FreeBSD, and macOS and requires zero kernel TUN permissions or root privileges.

## Security invariants

The mesh operations plane enforces six mandatory controls:

- Separate sovereign identity: NDX-IP `ndi:` device keys stay separate from commercial marketplace `inst_*` keys.
- Customer-owned roots: customers own every trust anchor, enrollment pin, and recovery share.
- Mandatory hybrid post-quantum TLS 1.3: every overlay connection requires `X25519MLKEM768` or `SecP384r1MLKEM1024` with ALPN `h2` and no TLS resumption.
- Default-deny flow exports: remote peers can invoke flows listed explicitly in `sentinel.yaml` under `exports.flows` only.
- Narrowed execution authority: remote calls map the verified `ndi:` peer identity, `IPCapability`, and `ServiceGrant` into a restricted execution scope and never inherit operator privileges.
- Fail-closed revocation and rollback defense: signed bundle updates drop revoked sessions immediately and reject lower generation numbers.

## Configuration

The mesh uses two separate configuration layers:

- Project-level `sentinel.yaml` declares exported flows and federated event names.
- Machine-local `.sentinel/config.json` stores local mesh paths, mode, and optional local recovery socket settings.

### Project exports (`sentinel.yaml`)

Declare exported flows and allowed event names inside `sentinel.yaml`:

```yaml
exports:
  flows:
    - name: quote_summary
      flow: agent-quotes:summary
      capability: flow-invoke
      consequence: C2
      timeout: 30s
  events:
    - mesh.quotes.updated
```

If `exports.flows` is empty, remote callers cannot invoke any flow on that NDX Sentinel instance.

### Machine-local mesh settings (`.sentinel/config.json`)

Configure the local mesh runtime in `.sentinel/config.json`:

```json
{
  "mesh": {
    "enabled": true,
    "mode": "embedded",
    "bundle_path": "mesh/bundle.cbor",
    "pin_path": "mesh/pin.json",
    "state_path": "mesh/device-state.json",
    "dns_suffix": "ndx.internal",
    "dns_stale_grace": "15m",
    "ops_socket": "mesh/ops.sock"
  }
}
```

Relative paths resolve beneath the `.sentinel/` directory.
Two operating modes exist:

- `embedded`: runs the userspace WireGuard and hybrid TLS 1.3 engine inside the NDX Sentinel process using Mode 0 signed bundles.
- `broker`: connects to an out-of-process `ndx-netd` daemon over `broker_socket` so the harness holds no private NDX-IP keys.

The optional `ops_socket` opens a local `AF_UNIX` socket with mode `0600` for single-host CLI inspection without opening a TCP admin port.
On Linux and OpenBSD, the broker enforces kernel `SO_PEERCRED` peer-UID verification; FreeBSD enforces `LOCAL_PEERCRED`.

## Operations API (`/ops/v1/*`)

Every route runs over verified NDX-IP HTTP/2 connections only, with zero bearer fallback and zero debug bypass:

| Route | Service name | Consequence | Purpose |
|---|---|---|---|
| `GET /ops/v1/health` | `health-read` | C1 | Returns `ndi:` identity and active bundle generation |
| `GET /ops/v1/inventory` | `inventory-read` | C1 | Returns SRE name, kit names, and exported flow contracts |
| `GET /ops/v1/flows` | `flow-list` | C1 | Lists exported flow contracts without host paths or secrets |
| `POST /ops/v1/invocations` | `flow-invoke` | C2 | Invokes an exported flow with durable `operation_id` deduplication |
| `GET /ops/v1/executions/{id}` | `execution-read` | C1 | Returns caller-scoped execution status |
| `POST /ops/v1/events` | `event-publish` | C2 | Publishes a declared event with `hops` loop suppression |

A C1 read grant cannot invoke flows or publish events.
C2 writes require both a signed `IPCapability` and a signed `ServiceGrant` bound to the active TLS session.
The operations server persists `operation_id` receipts in bbolt so duplicate payloads return the original execution ID and conflicting payloads fail closed.

## CLI commands

<!-- ndx-ste-mode: procedure -->

Inspect local mesh health and generation:

```bash
sentinel -p /path/to/sre mesh status
```

Print the local NDX-IP device identity:

```bash
sentinel -p /path/to/sre mesh identity
```

Invoke an exported flow on a remote NDX Sentinel peer:

```bash
sentinel -p /path/to/sre mesh call \
  --target peer-b.ops.ndx.internal \
  quote_summary op-20261223-001 '{"limit":10}'
```

<!-- ndx-ste-mode: description -->

When `--target` is empty and `ops_socket` is configured, the CLI queries the local `0600` recovery socket.
When `--target` specifies a DNS name or `ndi:` device ID, the CLI opens the NDX-IP overlay client and dials the peer directly over IPv6 ULA WireGuard and hybrid TLS 1.3.

## Current scope and limits

In the current release, embedded mode uses Mode 0 signed bundles for static peer and grant distribution.
Broker mode (`ndx-netd`) supports both C1 service reads and signed C2 `POST` writes (`OperationID` forwarded as `X-Ndx-Operation-Id`), while inbound broker listeners remain a future upstream enhancement.
Direct NDX-IP directory sync (`ndx-ipd` with safe Raft WAL compaction and authenticated tip restarts) and relay failover (`ndx-relay` with rotated key admission) ship in `github.com/ndx-au/ndx-ip` and wire into NDX Sentinel in subsequent phases.
