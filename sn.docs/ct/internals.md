---
title: "Harness Internals — Code Architecture"
description: "Reference for harness packages, startup, subsystem connections, and flow execution."
type: Reference
tags: [internals]
status: stable
---

<!-- ndx-ste-mode: description -->

# Harness Internals — Code Architecture

Contributor reference for the Sentinel **harness** Go codebase. This document describes how subsystems are wired, where code lives, and how requests flow through the runtime. The **code is the source of truth**. User-facing behavior is also specified in harness `system-specs/` and the public guides in this docs SRE.

**Audience:** engineers modifying `internal/*`, `cmd/sentinel/*`, or debugging harness behavior at runtime.

For SRE/Lua development (kits, flows, triggers), see [Kit Development](/kit-development) and [Lua API Reference](/lua-api). For HTTP route catalogs, see [Harness HTTP Routes](/harness-http-routes) and `system-specs/api.yaml`.

---

## Scope and mental model

Sentinel separates two concerns:

| Layer | Location | Role |
|-------|----------|------|
| **Harness** | This repo (`internal/*`, compiled Server `snprod`/`sndev` or Companion `snlite`/`snlitedev` binary) | Runtime engine: HTTP API, Control v2 (`/v2/*`), unified Lua runtime (`flowcatalog`/`flowrun`/`capabilities`/`flowtest`), triggers, vault, state, kit discovery |
| **SRE** (Sentinel Runtime Environment) | External project directory (`-p`) | Git-tracked kits (`fl/`, `lib/`, `test/`, `fm/`, `pg/`, `tp/`, `pb/`, `ct/`), `shared/`, `sentinel.yaml` |

**1:1 deployment:** one harness process serves exactly one SRE. There is no multi-tenant mode or shared worker pool.

**Two processes in normal development:**

| Process | Default port | Entry |
|---------|--------------|-------|
| Harness API | 8080 | `sentinel harness start -p <sre>` |
| Dashboard BFF | 9090 | `sentinel dashboard start --sre-location <sre>` |

The dashboard is a standalone process that proxies HTTP to the harness and maintains its own UI database. See [internal/dashboard/server.go](https://github.com/ndx-au/sentinel/blob/main/internal/dashboard/server.go).

**Embedded SRE content:** this repo does not contain kit directories. `./build.sh` syncs a minimal embed from sibling `../sre-init` for CLI scaffolding only — never add kits under this repo.

---

## Entry points and CLI layer

```
cmd/sentinel/main.go  →  commands.Execute()   # NDX Sentinel Server (snprod, sndev)
cmd/snlite/main.go    →  companion runtime    # NDX Sentinel Companion (snlite, snlitedev)
```

Server commands live under [cmd/sentinel/commands/](https://github.com/ndx-au/sentinel/tree/main/cmd/sentinel/commands); Companion entry points live under [cmd/snlite/](https://github.com/ndx-au/sentinel/tree/main/cmd/snlite) and share `internal/flowcatalog`, `internal/flowrun`, `internal/capabilities`, `internal/flowtest`, `internal/fsroot`, and `internal/control` while excluding Server-only packages (`pgx/v5`, AWS SDK, Docker, CMS, dashboard, MCP, and NDX-IP mesh) at compile time. Important groups:

| Command group | Purpose | Long-running? |
|---------------|---------|---------------|
| `sentinel harness start` | Bootstrap and run the harness | Yes |
| `sentinel dashboard start` | Standalone web UI (BFF, loopback) | Yes |
| `sentinel sre init\|test\|kit\|bundle\|secret\|config\|doctor\|storage` | Scaffolding, vault, and validation | No |
| `sentinel backup`, `db`, `approvals` | Operational utilities | No |
| `sentinel register`, `login`, `license` | Marketplace / licensing | No |
| `sentinel mcp proxy` | Signing proxy for MCP clients | Optional sidecar |
| `cmd/simulator -mode probe` | Adversarial probe runner (not a `sentinel` subcommand) | No |

**Critical convention:** harness subsystem wiring is centralized in [harness_bootstrap.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_bootstrap.go), not scattered across individual handlers. When adding a new runtime dependency, bootstrap is the integration point.

---

## Bootstrap sequence

`sentinel harness start` calls `BootstrapHarness` → `bootstrapFullHarness`, then `StartServices`, then starts HTTP listeners in [harness_start.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_start.go).

```mermaid
flowchart TD
  cli["sentinel harness start"] --> boot["BootstrapHarness"]
  boot --> appNew["app.New"]
  boot --> fm["flows.NewManager"]
  boot --> trig["TriggerRegistry + Scheduler + WebhookRouter + EventBus"]
  boot --> orch["orchestrator.NewOrchestrator + LoadAllKits"]
  orch --> regFlows["flowManager.RegisterKitFlows"]
  boot --> gw["api.NewGateway + setupRoutes"]
  boot --> start["StartServices"]
  start --> sched["Scheduler / Webhook / EventBus start"]
  start --> flowsLoad["FlowManager.LoadAllFlows"]
  cli --> gwListen["Gateway.Start goroutine"]
  cli --> watch["StartProjectWatcher"]
  cli --> mcpOpt["mcp.Server optional --mcp"]
```

### HarnessComponents inventory

The `HarnessComponents` struct in [harness_bootstrap.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_bootstrap.go) is the authoritative list of runtime subsystems:

| Field | Package | Role |
|-------|---------|------|
| `App` | `internal/app` | DI container (configuration, state, vault, Lua pool, forms, CMS cache, license) |
| `FlowManager` | `internal/flows` | Flow discovery, execution, trigger sync |
| `Orchestrator` | `internal/orchestrator` | Kit loading, Lua API registration, PG/RAG/AI wiring |
| `Scheduler` | `internal/triggers` | Cron trigger execution |
| `WebhookRouter` | `internal/triggers` | HTTP webhook ingress |
| `EventBus` | `internal/triggers` | Internal pub/sub |
| `TriggerRegistry` | `internal/triggers` | Persisted trigger CRUD |
| `TriggerSync` | `internal/triggers` | Flow-defined trigger table sync |
| `WSManager` | `internal/ws` | WebSocket bus |
| `Gateway` | `internal/api` | Main Chi HTTP server |
| `WPGateway` | `internal/api` | Optional wp-central ingress-only server |
| `KitLifecycle` | `internal/kit` | Per-kit reload, disable, enable |
| `KitCache` | `internal/kit` | Page render cache |
| `BackupManager` | `internal/backup` | Scheduled backups |
| `DockerOrch` | `internal/docker` | Compose stack management |
| `PhoneHome` | `internal/marketplace` | Registration check-in |
| `GitSync` | `internal/git` | Auto git pull/push when configured |
| `MCPServer` | `internal/mcp` | MCP streamable HTTP sidecar |
| `ProjectWatcher` | `internal/orchestrator` | fsnotify hot-reload |
| `MaintenanceMgr` | `internal/dbutil` | Kit DB maintenance cron jobs |

### WP-proxy-only mode

When `bootstrapWPProxyOnly` runs (through `--wp-proxy-only` paths), only `App`, vault/state, and a minimal `WPGateway` with `WithWPCentralIngressOnly()` are initialized. Flows, triggers, orchestrator, Lua, and marketplace subsystems are skipped.

### Start and shutdown order

**StartServices** ([harness_bootstrap.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_bootstrap.go)):

1. Scheduler → WebhookRouter → EventBus.
2. BackupManager schedule sync.
3. PhoneHome (optional).
4. WSManager (if enabled).
5. GitSync (if `sentinel.yaml` git.sync = `auto`).
6. FlowManager.LoadAllFlows.

**Gateway.Start** runs in a separate goroutine from `harness_start.go` (main + optional WPGateway).

**ShutdownServices** reverses startup: ProjectWatcher → PhoneHome → GitSync → MCP → WS → EventBus → Webhook → Scheduler → Gateways → App.Shutdown.

---

## Application container (`internal/app`)

[internal/app/app.go](https://github.com/ndx-au/sentinel/blob/main/internal/app/app.go) owns shared infrastructure created before subsystem wiring.

### Initialization order

```
Logger → StateManager → VaultManager → LuaPool → FormSystem → ContentCache → LicenseManager
```

### Shutdown order (reverse)

```
ContentCache → FormSystem → LuaPool → VaultManager → StateManager
```

### Options for lightweight CLI paths

`app.Options` supports skipping subsystems that CLI commands do not need:

| Flag | Effect |
|------|--------|
| `SkipVault` | No vault even if passphrase is set |
| `SkipLuaPool` | No Lua VM pool |
| `SkipFormSystem` | No form coordinator |

### Component interface

Lifecycle types are re-exported from [internal/health](https://github.com/ndx-au/sentinel/blob/main/internal/health) through [internal/app/component.go](https://github.com/ndx-au/sentinel/blob/main/internal/app/component.go):

```go
type Component interface {
    Start(ctx context.Context) error
    Stop(ctx context.Context) error
    Health() Status
}
```

Orchestrator, FormSystem, WSManager, and other subsystems implement this pattern where applicable.

---

## Configuration layers

Two configuration files serve different purposes (see [Configuration Guide](/configuration-guide)):

| Layer | File | Loader | Contains |
|-------|------|--------|----------|
| Machine infra | `.sentinel/config.json` | `config.Load` through koanf | `api.port`, `data_dir`, `vault_passphrase`, TLS, marketplace, WS |
| Project behavior | `sentinel.yaml` | `config.LoadProjectConfig` | `name`, `hotreload`, `git`, `wp_central`, `default_kit`, limits |

Environment variables (`SENTINEL_*`) override configuration file values. See [internal/config/env.go](https://github.com/ndx-au/sentinel/blob/main/internal/config/env.go).

### Build modes

Compile-time tags select behavior in [buildmode_dev.go](https://github.com/ndx-au/sentinel/blob/main/internal/config/buildmode_dev.go) vs [buildmode_prod.go](https://github.com/ndx-au/sentinel/blob/main/internal/config/buildmode_prod.go):

| Constant | `go build -tags dev` | Production (default) |
|----------|----------------------|----------------------|
| `DevModeAllowed` | `true` | `false` |
| `PrereleaseRegistrationBypass` | `false` | `false` |

Production builds require a valid marketplace license for flow/trigger **execution** (discovery and listing remain available).

---

## Package map

Top-level packages under [internal/](https://github.com/ndx-au/sentinel/tree/main/internal), grouped by role:

| Group | Packages | Role |
|-------|----------|------|
| **Core runtime** | `app`, `config`, `health`, `logger`, `safety`, `util`, `version` | DI, configuration, logging, crash recovery |
| **HTTP surface** | `api`, `httputil`, `requestparams`, `clientip` | Chi gateway, handlers, middleware, brevity routes, client IP |
| **Execution** | `flows`, `luavm`, `lua`, `connectors`, `modules`, `luatest`, `luautil`, `execution` | Flow lifecycle, sandbox, `sn.*` registration, execution authority |
| **Kit platform** | `orchestrator`, `kit`, `scaffold`, `templates`, `templatesync`, `library`, `skills` | Discovery, loading, pages/forms, API library, skills |
| **Triggers & events** | `triggers`, `events` | Cron, webhooks, event bus, flow-defined triggers |
| **Forms & UI data** | `forms`, `cache`, `uploads`, `yaml`, `core` | FormSystem, template pipeline, submissions |
| **Persistence** | `state`, `vault`, `dbutil`, `pgmanager` | SQLite state, encrypted vault, kit DBs, PG pools |
| **Content** | `cms`, `ccms`, `theme`, `storage`, `storagebundle` | File CMS cache (`cms.db`), collection CMS, XSLT themes, S3-compatible storage |
| **Realtime** | `ws` | WebSocket bus + Lua bindings |
| **Security** | `security`, `auth`, `fsaccess` | Audit logging, auth helpers, filesystem policy enforcer |
| **Ops & integration** | `docker`, `backup`, `git`, `marketplace`, `mcp`, `probes`, `mail`, `observability` | Compose stacks, backups, SKM, MCP server, mail, traces |
| **AI / RAG** | `ai`, `rag`, `session` | AI client, RAG control plane, memory sessions |
| **Dashboard** | `dashboard`, `dashboardinstance`, `guilauncher`, `harnessinstance` | Standalone BFF + SQLCipher UI DB, instance discovery, GUI launcher |
| **CLI & embed** | `cli`, `static`, `sreinit` | Terminal formatting, embedded assets |
| **Testing** | `testutil`, `luatest` | Harness unit/integration helpers |

**Note:** `internal/router` exists for unified messaging experiments but is **not wired** into the main harness bootstrap path.

---

## Kit discovery and orchestrator

The path from SRE files to running flows:

```mermaid
flowchart LR
  sre["SRE root"] --> discover["kit.DiscoverKits"]
  discover --> load["kit.LoadKit"]
  load --> registry["KitRegistry.RegisterOrReplace"]
  registry --> orch["Orchestrator.LoadAllKits"]
  orch --> flows["FlowManager.RegisterKitFlows"]
  flows --> loadFlows["FlowManager.LoadAllFlows"]
```

### Discovery rules

1. **`kit.DiscoverKits(sreRoot)`** — scans for directories matching `{ns}.{name}/kit.yaml` ([discover.go](https://github.com/ndx-au/sentinel/blob/main/internal/kit/discover.go)).
2. **`kit.LoadKit(path)`** — parses manifest and auto-discovers subdirectories ([loader.go](https://github.com/ndx-au/sentinel/blob/main/internal/kit/loader.go)):

   | Directory | Content |
   |-----------|---------|
   | `fl/` | Flow Lua scripts |
   | `pg/` | Kit pages (YAML and/or Lua merge scripts) |
   | `fm/` | Form YAML definitions |
   | `cn/` | Connectors |
   | `md/` | Modules |
   | `dd/` | Data definitions (YAML). Loader discovers `dd/`, not `db/`. |
   | `tp/` | Go HTML templates (`*.gohtml`). Not trigger YAML. |

3. **`Orchestrator.LoadAllKits`** — initializes PG manager, kit DB manager, library service, AI client, RAG manager, memory sessions, then calls `loadKitsFromDisk` ([registry.go](https://github.com/ndx-au/sentinel/blob/main/internal/orchestrator/registry.go)).

### Flow ID convention

Canonical internal ID is `{ns}-{name}:{flow}` (dots in the kit directory become dashes). Slash alias `{ns}.{name}/{flow}` is also accepted. HTTP is `/fl/{ns}.{name}/{flow}`:

```
sn.core-agent/fl/assistant.lua  →  sn-core-agent:assistant
HTTP: GET /fl/sn.core-agent/assistant
slash alias: sn.core-agent/assistant
```

Colon IDs in HTTP (`/fl/{ns}-{name}:{flow}`) are a legacy fallback.

### Kit lifecycle

[KitLifecycle](https://github.com/ndx-au/sentinel/blob/main/internal/kit/lifecycle.go) coordinates per-kit reload, disable, and enable. It is wired in bootstrap and exposed through `/hl/kt/{ns}/{name}/rl|off|on`. Design details: [specs/kitlife.md](https://github.com/ndx-au/sentinel/blob/main/specs/kitlife.md).

---

## Flow execution path (unified M7 Lua runtime)

NDX Sentinel executes Lua flows through one shared runtime across both Server (`snprod`, `sndev`) and Companion (`snlite`, `snlitedev`):

- [`internal/flowcatalog/`](https://github.com/ndx-au/sentinel/tree/main/internal/flowcatalog) — zero-Lua discovery of `fl/*.lua`, optional `fl/*.yaml` sidecars (triggers, limits, input schemas, required capabilities), `lib/*.lua`, and `shared/*.lua`, compiled once per immutable catalog generation into shared `*lua.FunctionProto` values.
- [`internal/flowrun/`](https://github.com/ndx-au/sentinel/tree/main/internal/flowrun) — allocates a fresh, allowlisted sandboxed `LState` per invocation and per nested `sn.flow.call()`, injecting data-only `ctx` (`id`, `flow`, `kit`, `input`, `trigger`, `meta`), `sn.log.*`, and generation-pinned `require()`.
- [`internal/capabilities/`](https://github.com/ndx-au/sentinel/tree/main/internal/capabilities) — implements the portable `sn.*` capability surface (`sn.json`, `sn.base64`, `sn.clock`, `sn.crypto`, `sn.http` with default-deny egress, `sn.fs` via `internal/fsroot`, `sn.db`, `sn.kv`, opaque destination-bound `sn.secret.ref`, `sn.event.emit`, `sn.flow.call`, and `sn.mail.send` via `internal/smtputil`).
- [`internal/flowtest/`](https://github.com/ndx-au/sentinel/tree/main/internal/flowtest) — deterministic `sre test` runner for `test/*.yaml` fixtures and `test/*_test.lua` unit tests with virtual clocks, stubbed HTTP/secrets, and disposable in-memory SQLite.
- [`internal/flows/manager.go`](https://github.com/ndx-au/sentinel/blob/main/internal/flows/manager.go) — Server bridge between HTTP/triggers, `flowrun.Engine`, execution admission, and state persistence.

Legacy `internal/connectors`, `internal/modules`, `internal/luavm/pool.go`, `cn/`, `md/`, and `setup()`/`main()`/`cleanup()` lifecycle hooks are retired. Every flow file returns one function:

```lua
return function(ctx)
  sn.log.info("running " .. ctx.flow)
  return { ok = true }
end
```

### Sandbox and isolation guarantees

- Each invocation opens only an explicit allowlist of safe Lua standard libraries (`load`, `loadstring`, `loadfile`, `dofile`, `os`, `io`, `debug`, `module`, `collectgarbage`, `setfenv`, `getfenv`, `newproxy`, and unrestricted `package` searchers are removed).
- Every invocation and nested `sn.flow.call()` runs in a fresh `LState` (never pooled across calls) with inherited cancellation, earliest deadline, intersected authority, and decremented recursion depth.
- Plaintext secrets never enter Lua memory; `sn.secret.ref(name)` yields an immutable opaque Go userdata handle resolved only inside host transports (`sn.http`, `sn.mail`) after destination allowlist verification.

Triggers (cron, webhook, event, form, manual) are declared in `fl/<name>.yaml` sidecars (zero Lua executed during discovery/sync) and all converge on the same `flowrun.Engine` execution path.

---

## HTTP gateway (`internal/api`)

[internal/api/gateway.go](https://github.com/ndx-au/sentinel/blob/main/internal/api/gateway.go) is the harness HTTP surface.

### Middleware chain

Order in `setupMiddleware()`:

```
requestLimits → stripTrailingSlash → CORS (only if origins set) → requestID → recoverer → auth → IP filter (optional)
```

`requestLimits` is first. CORS middleware is installed only when `corsOrigins` is non-empty. Harness bootstrap currently passes `nil`, so CORS is unwired. There is no `api.cors_origins` config field.

| Middleware | Behavior |
|------------|----------|
| `authMiddleware` | Bearer tokens or Ed25519 signatures. Skipped in debug mode (IP whitelist enforced instead) |
| `ipFilterEngine` | Per-service path rules (harness vs wp-proxy) |
| Public keys | Loaded from `{SRE}/.sentinel/pub-keys/*.pub` for dashboard/agent signatures |

MCP reuses harness auth through `Gateway.HTTPAuthMiddleware()` ([harness_mcp.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_mcp.go)).

### Response contract

JSON `writeError` uses HTTP 200 with:

```json
{"ok": false, "err": "CODE", "code": "CODE", "msg": "human-readable message", "req_id": "..."}
```

Detect failure with `ok === false` / `err`. This is **not** always HTTP 200: OPTIONS 204 (if CORS is wired), WS disabled 503, form HTML 4xx/5xx/302, CMS HTML render 4xx/5xx, git handlers 4xx/5xx. Do not return 4xx/5xx from JSON `writeError` for application errors.

### Dependency injection

Optional subsystems attach through `GatewayOption` functions during `NewGateway`. They include the vault, forms, kit registry, triggers, Docker, RAG, and AI. Other subsystems include the marketplace, backups, WebSockets, CMS cache, FS enforcer, and TLS manager.

### Route catalog

Routes are registered in `setupRoutes()`. Prefixes follow the brevity regime (`/fl`, `/ex`, `/tr`, `/wh`, `/kt`, …). Do not duplicate the full table here — use:

- [Harness HTTP Routes](/harness-http-routes).
- `system-specs/api.yaml`.
- [sre-url-map.md](https://github.com/ndx-au/sentinel/blob/main/sre-url-map.md).

---

## Trigger engine

Package: [internal/triggers/](https://github.com/ndx-au/sentinel/tree/main/internal/triggers)

| Component | Responsibility |
|-----------|----------------|
| `TriggerRegistry` | CRUD for triggers. Persisted in state DB |
| `Scheduler` | Cron jobs through robfig/cron. Also hosts system maintenance jobs |
| `WebhookRouter` | HTTP POST ingress. HMAC/bearer auth, rate limits |
| `EventBus` | Pattern-matched pub/sub. Used by forms, WS, phone-home |
| `FlowTriggerSync` | Reads declarative `fl/*.yaml` sidecars when flows load (zero Lua executed). Syncs to registry |

Trigger types: **cron**, **webhook**, **event**, **manual**, **form**.

Flow-defined triggers live in declarative `fl/<name>.yaml` sidecars. `internal/triggers` has zero Lua imports.

---

## Form system

Package: [internal/forms/](https://github.com/ndx-au/sentinel/tree/main/internal/forms)

`FormSystem` is a coordinator implementing `core.Component`:

| Sub-component | Role |
|---------------|------|
| YAML loader | Parses form definitions from kit `fm/` |
| Template loader/renderer | Go templates + optional Lua before/after hooks |
| Cache manager | Response cache under `{data_dir}/cache/responses` |
| Upload manager | Multipart file handling |
| Event coordinator | On submission, executes wired flows through EventExecutor |

Bootstrap wires:

- `FormSystem.SetEventExecutor(flowManager)` — form submissions trigger flows.
- `FormSystem.EventCoordinator().SetKitFlowGuard(KitLifecycle)` — disabled kits block form-triggered flows.
- `ProjectWatcher` reloads forms/templates on file change when hot-reload is enabled.

---

## State, vault, and on-disk artifacts

Cross-reference [The `.sentinel/` directory](/sentinel-directory) for operator-facing inventory. Code ownership:

| Artifact | Package | Resolved path |
|----------|---------|---------------|
| Executions, triggers, audit, AI policy | `state` | `{data_dir}/state.db` |
| Control v2 durable ledger & C3 approvals | `control` | `{data_dir}/control.db` (+ `control.db.lock`, `control.json`) |
| Secrets | `vault` | `{data_dir}/vault.db` (AES-256-GCM) |
| CMS parsed cache | `cms` | `{data_dir}/cms.db` |
| Form response cache | `forms` / `cache` | `{data_dir}/cache/responses` |
| Uploads | `uploads` | `{data_dir}/uploads` |
| Crash reports | `safety` | `{data_dir}/crash/` |
| Dashboard UI state | `dashboard` | Separate SQLCipher DB (not in harness data_dir) |

`data_dir` defaults relative to SRE root through `.sentinel/config.json`. State DB encryption uses SQLCipher when `state.encrypt_db` is enabled.

Kit-scoped SQLite databases live at `{projectRoot}/.sentinel/data/{ns}.{name}.db` and are managed by `kit.KitDatabaseManager`. The loader discovers data definitions from kit `dd/`, not `db/`.

Triggers are declared in `fl/<name>.yaml` sidecars, not under `tp/`. `tp/` is Go HTML templates.

Workspace-confined file access runs through `sn.fs.*` backed by `internal/fsroot`.

---

## Hot reload

[ProjectWatcher](https://github.com/ndx-au/sentinel/blob/main/internal/orchestrator/project_watcher.go) uses fsnotify with debouncing (default 100ms) when started through `StartProjectWatcher`.

Monitored changes inside kit directories:

| Path pattern | Action |
|--------------|--------|
| `fl/*.lua`, `fl/*.yaml` | Flow and sidecar catalog reload |
| `lib/`, `shared/` | Lua library catalog reload |
| `fm/` | Form YAML reload |
| `pg/`, `tp/` | Page/template reload |
| `ct/` | CMS content cache rebuild |
| `kit.yaml` | Kit manifest reload |

Skill twins (`.md` siblings) are auto-spawned for supported extensions (including `.lua`, `.yaml`, and `.gohtml`).

Gated by project configuration: `sentinel.yaml` → `hotreload` configuration, including `yaml_reload_mode` (`full` or `safe`).

SRE-wide reload is also available through `POST /hl/reload` and `SIGUSR1` to the harness process.

---

## Satellite processes and integrations

### Dashboard BFF

[internal/dashboard/server.go](https://github.com/ndx-au/sentinel/blob/main/internal/dashboard/server.go):

- Discovers running harness instances (port scan).
- Proxies REST to harness. Maintains local SQLCipher DB for UI preferences.
- Own WebSocket server fans out harness events to browser clients.
- Does **not** execute Lua flows directly.

### MCP server

[internal/mcp/](https://github.com/ndx-au/sentinel/tree/main/internal/mcp) — optional sidecar enabled with `sentinel harness start --mcp`. Listens on API port + 100 by default. See [MCP Agent Integration](/mcp-agent-integration).

### Marketplace

[internal/marketplace/](https://github.com/ndx-au/sentinel/tree/main/internal/marketplace):

- `LicenseManager` — Ed25519 license verification. Gates flow execution in prod.
- `Installer` — kit download with signature verification.
- `AuthManager` — SKM OAuth token storage.
- `CheckIn` — phone-home registration telemetry.

### Docker orchestrator

[internal/docker/](https://github.com/ndx-au/sentinel/tree/main/internal/docker) manages compose stacks from templates in [internal/static/docker-templates/](https://github.com/ndx-au/sentinel/tree/main/internal/static/docker-templates). Exposed through `/docker` API routes and dashboard.

### Control v2 & Companion (`internal/control`, `internal/companion`, `internal/localapi`, `internal/localnet`)

- [`internal/control/`](https://github.com/ndx-au/sentinel/tree/main/internal/control) — edition-independent `/v2/*` HTTP contract, durable SQLite intent-before-dispatch ledger (`control.db` + sibling `control.db.lock`), and HMAC-SHA256 C3 approval enforcement.
- [`internal/companion/`](https://github.com/ndx-au/sentinel/tree/main/internal/companion), [`internal/localapi/`](https://github.com/ndx-au/sentinel/tree/main/internal/localapi), and [`internal/localnet/`](https://github.com/ndx-au/sentinel/tree/main/internal/localnet) — lightweight Companion runtime (`cmd/snlite`) enforcing literal loopback or `0600` Unix socket binding only, with outbound HTTPS allowlisting and opaque vault secrets.

### NDX-IP mesh operations (`internal/mesh`)

[`internal/mesh/`](https://github.com/ndx-au/sentinel/tree/main/internal/mesh) — optional sovereign post-quantum IPv6 ULA overlay (`github.com/ndx-au/ndx-ip`) serving `/ops/v1/*` on Server, supporting Mode 0/1/2 streams, multi-endpoint `directory_urls` failover, NAT relay failover, and `broker_socket` delegation to `ndx-netd`.

### Workspace filesystem confinement (`internal/fsroot`, `internal/fsaccess`)

[`internal/fsroot/`](https://github.com/ndx-au/sentinel/tree/main/internal/fsroot) enforces pure-stdlib rooted, symlink-safe kit read-only and workspace read-write I/O for `sn.fs.*`. [`internal/fsaccess/`](https://github.com/ndx-au/sentinel/tree/main/internal/fsaccess) enforces optional policy controls exposed through `/fs/pl`.

### Git sync

[internal/git/](https://github.com/ndx-au/sentinel/tree/main/internal/git) — when `sentinel.yaml` sets `git.sync: auto`, `GitSyncManager` runs periodic pull/push and emits events on the EventBus.

---

## Build, test, and conventions

### Build

Always use `./build.sh` — syncs minimal sre-init embed before compile. Do not run bare `go build` on a clean checkout.

### Integration testing

Use an external SRE:

```bash
sentinel harness start -p ../SRE/test --daemon
sentinel dashboard start --sre-location ../SRE/test
```

Override with `$SENTINEL_TEST_SRE`. **Never** add kit directories or flows under this repo.

Unit tests use `t.TempDir()` or [internal/testutil](https://github.com/ndx-au/sentinel/tree/main/internal/testutil).

### Code conventions

| Convention | Pattern |
|------------|---------|
| Interfaces | `interfaces.go` per package |
| Errors | Package-level vars: `var ErrNotFound = errors.New("...")` |
| Logging | slog-style: `logger.Error("msg", "key", val, "error", err)` |
| API naming | Brevity regime: two-char routes and query params |
| Route changes | Require explicit approval before modifying router table |
| Docs sync | Update harness `system-specs/` and the public guides in ndx-au/sentinel-docs when behavior changes |

### Changing routes

Before modifying routes in `gateway.setupRoutes()`, pause and confirm with maintainers. Update harness `system-specs/api.yaml`, [Harness HTTP Routes](/harness-http-routes), and harness `sre-url-map.md` together.

---

## Related references

| Resource | Purpose |
|----------|---------|
| [CLAUDE.md](https://github.com/ndx-au/sentinel/blob/main/CLAUDE.md) | Agent rules, package layout summary, common mistakes |
| [specs/kitlife.md](https://github.com/ndx-au/sentinel/blob/main/specs/kitlife.md) | Kit enable/disable and reload design |
| [system-specs/](https://github.com/ndx-au/sentinel/tree/main/system-specs) | Machine-readable API, configuration, trigger, Lua contracts |
| [sre-url-map.md](https://github.com/ndx-au/sentinel/blob/main/sre-url-map.md) | URL construction cheat sheet |
| [sre4agents.md](https://github.com/ndx-au/sentinel/blob/main/sre4agents.md) | Full SRE development reference |
| `.claude/skills/sn-go-*` | Per-subsystem harness skills (lua, triggers, forms, configuration, security, dashboard, …) |
| [The .sentinel/ directory](/sentinel-directory) | On-disk artifact inventory |
| [MCP Agent Integration](/mcp-agent-integration) | MCP server setup |
| [Adversarial Testing](/adversarial-testing) | Probe runner for harness QA |

---

## Key source files (quick index)

| Concern | Primary file |
|---------|--------------|
| CLI entry | [cmd/sentinel/main.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/main.go) |
| Harness wiring | [cmd/sentinel/commands/harness_bootstrap.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_bootstrap.go) |
| Harness runtime loop | [cmd/sentinel/commands/harness_start.go](https://github.com/ndx-au/sentinel/blob/main/cmd/sentinel/commands/harness_start.go) |
| App container | [internal/app/app.go](https://github.com/ndx-au/sentinel/blob/main/internal/app/app.go) |
| HTTP gateway | [internal/api/gateway.go](https://github.com/ndx-au/sentinel/blob/main/internal/api/gateway.go) |
| Flow execution | [internal/flows/manager.go](https://github.com/ndx-au/sentinel/blob/main/internal/flows/manager.go) |
| Kit loading | [internal/orchestrator/registry.go](https://github.com/ndx-au/sentinel/blob/main/internal/orchestrator/registry.go) |
| Kit discovery | [internal/kit/discover.go](https://github.com/ndx-au/sentinel/blob/main/internal/kit/discover.go), [loader.go](https://github.com/ndx-au/sentinel/blob/main/internal/kit/loader.go) |
| Hot reload | [internal/orchestrator/project_watcher.go](https://github.com/ndx-au/sentinel/blob/main/internal/orchestrator/project_watcher.go) |
| Flow catalog & runtime | [internal/flowcatalog/](https://github.com/ndx-au/sentinel/tree/main/internal/flowcatalog), [internal/flowrun/](https://github.com/ndx-au/sentinel/tree/main/internal/flowrun) |
| Portable capabilities | [internal/capabilities/](https://github.com/ndx-au/sentinel/tree/main/internal/capabilities), [internal/fsroot/](https://github.com/ndx-au/sentinel/tree/main/internal/fsroot) |
| Control v2 ledger | [internal/control/ledger.go](https://github.com/ndx-au/sentinel/blob/main/internal/control/ledger.go), [http.go](https://github.com/ndx-au/sentinel/blob/main/internal/control/http.go) |
| Companion runtime | [cmd/snlite/main.go](https://github.com/ndx-au/sentinel/blob/main/cmd/snlite/main.go), [internal/companion/](https://github.com/ndx-au/sentinel/tree/main/internal/companion) |
| NDX-IP mesh | [internal/mesh/](https://github.com/ndx-au/sentinel/tree/main/internal/mesh) |
| Configuration | [internal/config/config.go](https://github.com/ndx-au/sentinel/blob/main/internal/config/config.go) |
| Dashboard | [internal/dashboard/server.go](https://github.com/ndx-au/sentinel/blob/main/internal/dashboard/server.go) |
