---
title: "Harness HTTP route reference"
description: "Reference for harness HTTP route prefixes, default kit behavior, keyhole configuration, and dashboard proxy mappings."
type: Reference
tags: [api, routes]
status: stable
---

<!-- ndx-ste-mode: description -->

# Harness HTTP route reference

This document lists HTTP paths on `api.port` (default `8080`). [HTTP API Reference](/api-reference) gives usage examples and payloads. This page describes route prefixes, the default kit, and keyhole configuration.

---

## Conventions

- JSON `writeError` responses use HTTP **200** with `{ok: false, err, code, msg, req_id}`. Detect failure with `ok === false` / `err`. Not always HTTP 200: OPTIONS 204 (only if CORS is wired), WS disabled 503, form HTML 4xx/5xx/302, CMS HTML render 4xx/5xx, git 4xx/5xx.
- Short prefixes follow the brevity regime for **core automation** (`/fl`, `/ex`, `/hl`, `/tr`, …).
- **Content planes** use clear multi-character names: `/fcms`, `/ccms` (see [Content planes](/content-planes)).
- Auth: in production mode, Bearer token or dashboard signing (`X-Sn-Sig`) applies except for explicitly public routes (see `system-specs/api.yaml`).

---

## Health and kit inventory

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/hl` | Health and component summary |
| GET | `/hl/runtime` | Runtime metadata (`sre_path`, `cwd`, project name, `public_url` from `sentinel.yaml`) |
| GET | `/hl/kt` | List discovered kits (`ok`, `kits[]` with `on` per kit) |
| GET | `/mcp` | MCP sidecar status + catalog (never tokens or license keys) |
| POST | `/hl/reload` | Full SRE reload (`kits_loaded`, `flows_registered`, `flows_removed`) |
| POST | `/hl/kt/{ns}/{name}/rl` | Reload one kit from disk |
| POST | `/hl/kt/{ns}/{name}/off` | Disable kit at runtime (optional body `{reason}`) |
| POST | `/hl/kt/{ns}/{name}/on` | Enable kit and reload from disk |

The dashboard and probes use **`GET /hl/kt`** for kit inventory (not `/hl/k`). Per-kit lifecycle routes are proxied by the dashboard BFF under `/api/dashboard/harness/kt/{ns}/{name}/rl|off|on` (see `specs/kitlife.md`).

---

## Default kit and keyhole (`keyhole` in `.sentinel/config.json`)

These interact **only when** `sentinel.yaml` sets **`default_kit`** (namespace + kit name). They control whether normal **kit HTTP routes** (`/kt/{ns}/{name}/...`) are registered on the main listener and how the **catch-all** page handler behaves.

| `keyhole` | Normal `/kt/...` routes | Notes |
|-----------|-------------------------|--------|
| **`blocked`** (default when empty) | **Not** mounted on the root router | The default kit owns **`GET /*`** for public pages. **`GET /hl/kt`** is still registered so APIs and the dashboard can list kits. |
| **`header`** | Mounted, but **`X-Sentinel-Keyhole`** + Bearer required | Lets operators hit `/kt/...` URLs while keeping public traffic on the default kit. |
| **Prefix** (for example `"_"`) | Mounted under **`/{prefix}/kt/...`** | Normal kit URLs move under the prefix. Root stays with the default kit. |

Without `default_kit`, the harness registers full kit routes at **`/kt/...`** as usual. `keyhole` still resolves internally but the default-kit catch-all is not used.

---

## Flows, executions, logs

| Prefix | Purpose |
|--------|---------|
| `/fl` | Flow definitions and runs |
| `/ex` | Execution history and per-exec log streams (`/ex/{id}/lg`) |
| `/lg` | Log streams (including `/lg/live`) |

---

## Control v2 API (`/v2/*`)

NDX Sentinel Server and NDX Sentinel Companion expose the same authenticated Control v2 contract under `/v2/*`.
Both editions back `/v2/*` with a durable SQLite intent-before-dispatch ledger (`.sentinel/control.db` on Companion).

| Method | Path | Purpose |
|--------|------|---------|
| `GET` | `/v2/identity` | Return `edition`, `product`, `build`, `version`, authenticated `principal`, and optional `harness` |
| `GET` | `/v2/capabilities` | Return `api_version` (`"2"`) and boolean capability flags (`proposal.durable`, `approval.native_review`, `mcp.stdio`, and edition flags) |
| `POST` | `/v2/operations` | Record intent, check C3 approval policy, and dispatch a flow with `operation_id` |
| `GET` | `/v2/operations/{id}` | Read operation state, execution details, and receipt by `operation_id` |
| `GET` | `/v2/executions` | List durable executions from the ledger (`limit`, `cursor`, `blobs`) |
| `GET` | `/v2/executions/{id}` | Read execution state and receipt by `execution_id` |
| `GET` | `/v2/executions/{id}/logs` | Return structured execution logs (`level`, `msg`) |
| `POST` | `/v2/proposals` | Submit a durable proposal (`source.create`, `source.write`, `kit.scaffold`, `kit.reload`, `flow.run`) |
| `GET` | `/v2/proposals` | List durable proposals for the caller principal (`limit`) |
| `GET` | `/v2/proposals/{id}` | Read proposal details, diff, declared effects, and `intent_digest` |
| `POST` | `/v2/proposals/{id}/apply` | Apply an approved proposal after precondition checks |
| `POST` | `/v2/proposals/{id}/cancel` | Cancel a pending proposal |
| `GET` | `/v2/health/live` | Liveness probe (`{ok: true}`) |
| `GET` | `/v2/health/ready` | Readiness probe (`{ok: true}`) |
| `GET` | `/v2/diagnostics` | Return ledger diagnostics and mesh runtime diagnostics (`null` when mesh is inactive) |

The ledger records intent and consumes signed approvals in one transaction before dispatch.
Reusing an `operation_id` with different input returns `INTENT_CONFLICT`.
Reopening an interrupted execution after a crash marks the record `OUTCOME_UNCERTAIN` and prevents automatic redispatch.
Interrupted proposal applies move from `applying` to `unknown_outcome` during startup recovery.

For consequence class `C3` or flows listed in `.sentinel/control.json`, the server requires an intent-bound HMAC-SHA256 approval envelope.
Missing evidence returns `APPROVAL_REQUIRED`.
A mismatched pinned revision returns `STALE_AUTHORITY`.
An invalid signature, expired approval, or replayed approval returns `DENIED`.

On NDX Sentinel Companion (`snlite`), setting `api.hardened` to `true` closes direct `PUT /src/*` writes and unapproved reloads with `APPROVAL_REQUIRED`.
Legacy Hermes HMAC approvals on `POST /v2/operations` continue to work in hardened mode.
Dynamic trigger writes (`/tr`) return HTTP 501 with `UNSUPPORTED`.
Use event-driven form or kit sidecars on Companion instead of dynamic trigger writes.

---

## Triggers, secrets, data services

| Prefix | Purpose |
|--------|---------|
| `/tr` | Trigger CRUD |
| `/sc` | Vault-backed secrets |
| `/pg` | PostgreSQL connection registry |
| `/st` | Storage points (S3-compatible) |
| `/fm` | Global forms index (non-kit-scoped) |

---

## Kit HTTP surface (`/kt/...`)

When kit routes are registered (see keyhole table):

| Pattern | Purpose |
|---------|---------|
| `/kt/{ns}/{name}` | Kit page |
| `/kt/{ns}/{name}/{page}` | Named page |
| `/kt/{ns}/{name}/fm/{form}` | Kit form GET/POST |
| `/kt/{ns}/{name}/pb/*` | Public bundle assets |
| `/kt/{ns}/{name}/pv/*` | Private assets (local-only middleware) |
| `/kt/{ns}/{name}/wh/*` | Kit webhooks |

---

## fcms — file CMS (`/fcms`, legacy `/cm` `/ct`)

Git-native Markdown content in kit `ct/` directories (**fcms** plane). Slash kit paths in URLs.

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/fcms` (alias `/cm`) | List all content slugs |
| GET | `/fcms/{ns}/{name}/*` (alias `/cm/...`) | Parsed content (JSON). `?raw=1` for editor round-trip |
| GET | `/fcms/{ns}/{name}/_tree` | Hierarchical slug tree |
| GET | `/fcms/{ns}/{name}/_meta` | Folder → form name (`cms_metadata`) |
| POST | `/fcms/{ns}/{name}` | Create `ct/{slug}.md` |
| PUT | `/fcms/{ns}/{name}/*` | Update content |
| DELETE | `/fcms/{ns}/{name}/*` | Delete content |
| GET | `/fcms/render/{ns}/{name}/{template}/*` (alias `/ct/...`) | Render HTML through `tp/{template}.gohtml` (no Lua VM) |

Full operator guide: [fcms operator guide](/sentinel-cms). Content planes: [Content planes](/content-planes).

## ccms — collection CMS (`/ccms`)

Postgres collections through Graphile (default host port **1880**). Independent of fcms content cache.

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/ccms/status` | Data plane + migrations + pub form count |
| GET | `/ccms/forms` | Live shippable form catalog |
| GET | `/ccms/{ns}/{name}/forms/{form}` | Editor form (HTML) or JSON (`?fmt=json`) |
| POST | `/ccms/{ns}/{name}/forms/{form}` | Submit through Graphile (fail closed if Graphile down) |
| GET | `/ccms/{ns}/{name}/forms/{form}/list` | Minimal list/browse surface |
| GET | `/ccms/{ns}/{name}/collections/{collection}` | Public list HTML when the collection is published |
| GET | `/ccms/{ns}/{name}/collections/{collection}/{key}` | Public detail HTML when the collection is published |

Editor and public handlers resolve the live Graphile schema.
A compound key uses query parameters `k.{part}`.
A single `id` value does not select a compound-key row.

CLI: `sentinel ccms migrate|validate|status|install-refkit`.

---

## MCP operator status (`GET /mcp`)

This endpoint returns a read-only snapshot of the optional MCP sidecar (`sentinel harness start --mcp`). It returns HTTP 200 with `{ok: true, ...}`. The tool, resource, and prompt catalog remains visible when `enabled` is false. Operators can inspect the risk ceiling. The response excludes bearer tokens, vault values, and occupy license keys.

The dashboard page `GET /mcp` and BFF handler `GET /api/dashboard/mcp` (not a path rewrite) fetch this payload. Details: [MCP Agent Integration](/mcp-agent-integration).

---

## Other major prefixes

| Prefix | Purpose |
|--------|---------|
| `/ws` | WebSocket bus (harness) |
| `/wh/*` | Global webhooks |
| `/docker/*` | Compose stacks |
| `/lib/*` | API library vendors |
| `/ai/*`, `/rag/*` | Built-in AI endpoints. Built-in AI is on hold. |
| `/bk/*` | Backups |
| `/src/*` | Source file API |
| `/schema/*` | Schema helpers |
| `/cfg/*` | Configuration API (`/cfg/project`, `/cfg/ip-filters`) |
| `/fs/pl`, `/fs/test` | Filesystem access policies (FS Control) |
| `/st/export`, `/st/import`, `/st/{id}/objects` | Storage bundle export/import and object listing |
| `/lib/{id}/validate` | `POST` vendor credential validation |
| `/docker/capability`, `/docker/templates` | Docker host capability and templates |
| `/cm/wp/*` | WordPress content plane (when WP-central is enabled) |
| `/mk/*` | Marketplace (SKM) |
| `/cert/*` | TLS CA / server cert distribution |
| `/panic/recent` | Recovered panic events |
| `/ws/cfg`, `/ws/cn`, `/ws/dbg` | WS observability (HTTP) |

---

## Dashboard proxy mapping

The standalone dashboard rewrites friendly paths to harness brevity paths (see `internal/dashboard/proxy.go`). Examples:

- `/api/flows` → `/fl`.
- `/api/executions` → `/ex`.
- `/api/health` → `/hl`.
- `/api/kt` or `/api/k` → `/hl/kt`.
- `/api/kt/{ns}/{name}/pb/...` → `/kt/{ns}/{name}/pb/...` (public bundle; not `/hl/kt`).
- `/api/dashboard/mcp` is a **BFF handler** (`handleAPIMCP`), not a `translatePath` rewrite.
- `/api/fs/*` → `/fs/*`.

---

## Spec sources

- Machine-readable overview: `system-specs/api.yaml`.
- Kits and kit URLs: `system-specs/kits.yaml`.
- Short URL cheat sheet: `sre-url-map.md`.

When changing routes in code, update those specs and this document per project conventions.
