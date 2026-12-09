---
title: "Getting Started with Sentinel"
description: "How to install Sentinel, create a project, run your first flow, and use the core components."
type: Guide
tags: [getting-started]
status: stable
---

<!-- ndx-ste-mode: description -->

# Getting Started with Sentinel

This guide introduces Sentinel for developers, operators, and AI agents. It explains how to install Sentinel and run your first flow.

---

## What is Sentinel?

Sentinel is a **git-native orchestration harness**. It defines, schedules, and executes automated workflows. The harness is a compiled Go binary. It reads Lua scripts, YAML configuration, and supporting files from an SRE (Sentinel Runtime Environment). The harness provides an HTTP API, web dashboard, trigger engine, encrypted secret vault, and state database.

You write workflow logic in Lua. Sentinel runs the workflows and manages their triggers and state. The core runtime needs one binary and one folder. It does not need Redis, Celery, Kubernetes, or a Docker Compose stack.

**What makes Sentinel different from tools like Airflow, n8n, or Zapier?**

- **Real code, not YAML pipelines or visual nodes.** Your flows are Lua scripts with full programming constructs: loops, conditionals, error handling, string manipulation, HTTP calls. You are not limited to what a UI builder exposes.
- **Git-native by design.** Your entire project lives in a plain directory that you commit to Git. There is no separate database of workflow definitions, no export/import dance, no configuration drift. Git is the source of truth.
- **Single binary deployment.** The `sentinel` binary embeds Lua, SQLite, an encrypted vault, a web server, and a cron scheduler. A WebSocket bus is available when `ws.enabled` is true in `.sentinel/config.json`. You copy the binary to a host and point it at an SRE folder.
- **AI-first architecture.** Every code file gets an auto-generated `.md` "skill twin" that provides persistent context for AI agents. The HTTP API uses a brevity regime (short two-character endpoints like `/fl`, `/ex`, `/lg`) optimized for token-efficient consumption by language models. Sentinel is designed to be operated by humans and AI agents equally well.
- **Kit-based modularity.** Logic is organized into "kits" -- self-contained directories with their own flows, forms, databases, connectors, and web pages. Kits are the unit of reuse: you can share them, install them from a marketplace, or compose multiple kits in one project.

---

## How Sentinel Works

Understanding the architecture will help everything else make sense. There are only a few moving parts:

### The Harness (Go Binary)

The harness is the `sentinel` binary itself. It is the engine that does all the work:
- Starts an HTTP API server (default port 8080).
- Discovers and loads kits from the SRE directory.
- Registers flows and their triggers (cron schedules, webhook endpoints, event listeners).
- Executes Lua flows in a sandboxed virtual machine when triggered.
- Manages an encrypted secret vault for API keys and credentials.
- Maintains an SQLite database of execution history, logs, and state.
- Provides a WebSocket bus for real-time events when `ws.enabled` is true (default is false).

You do not modify the harness. It is a compiled binary that you download or build once.

### The SRE (Sentinel Runtime Environment)

The SRE is just a folder -- your project directory. It contains:
- `sentinel.yaml` -- your project's identity (name, version, description).
- `.sentinel/` -- machine-local state (configuration, vault, databases) that is gitignored.
- Kit directories (for example `sn.core-agent/`, `acme.billing/`) containing all your logic.

A Git repository can contain multiple SREs in subfolders. The default model places one SRE at the repository root. You can use `-p` to place each SRE in a subdirectory. Examples include `sentinel sre init -p central --wp-central` and `sentinel sre init -p edge --wp-edge`.

When the harness starts, it scans the SRE directory, discovers all kits, registers all flows and triggers, and begins serving the API. Everything the harness needs is in this folder.

New projects from `sentinel sre init` contain repository files (`CLAUDE.md`, `.gitignore`, `.gitattributes`, operator `README.md`, `AGENTS.md`) and a minimal `sentinel.yaml`. They contain **no kits by default**. `--starter-kits` defaults to **false**. Starter content comes from [ndx-au/sre-init](https://github.com/ndx-au/sre-init). Installation flags include `--with-bundle core`, `--starter-kits`, `--with-local <path>` for a local sre-init checkout, and `--force`. The WordPress profiles `--wp-central` / `--wp-edge` skip the wizard. `--wp-central` installs `sn.wp-central` and `sn.wp-preview`. Marketplace installation uses `--with-kit` / `--with-bundle` when SKM is configured.

### Kits

Kits are the organizational unit. Rather than throwing all your Lua scripts into one directory, you group related logic into kits. Each kit is a directory with a `kit.yaml` manifest and subdirectories for different types of content (flows, connectors, modules, forms, pages).

Kit directories follow a `{namespace}.{name}` naming convention. For example, `sn.core-agent` is a starter kit in the `sn` namespace. Example custom kits include `acme.billing` for billing and `acme.notifications` for notifications.

### Flows

Flows are Lua scripts that do actual work. Registration requires three lifecycle functions. Two more hooks are optional:

- `setup()` -- runs first, for initialization (required).
- `main()` -- the primary logic (required).
- `cleanup()` -- runs last, after success or failure (required).
- `failed(err)` -- runs if setup or main throws an error (optional; auto no-op if omitted).
- `timeout()` -- runs if the execution deadline is reached (optional).

Flows are discovered automatically from `fl/` directories inside kits. You do not need to register them anywhere -- just create a `.lua` file in the right place and restart (or let hot-reload pick it up).

### Triggers

Triggers connect flows to events. A flow without a trigger can still be run manually through the API or dashboard, but triggers let you automate execution. There are five types: cron (time-based schedules), webhook (incoming HTTP POST), event (internal pub/sub), manual (explicit API call), and form (user submission).

### Everything is Git-Tracked

Because the SRE is a plain folder, you simply `git init`, commit your files, and push. The `.sentinel/` directory is automatically gitignored (it contains machine-specific state like databases and vault files). Everything else -- your flows, kit manifests, forms, pages, connector definitions -- lives in Git. Deployment is `git pull` followed by a restart.

---

## Prerequisites

**Required:**
- **Git** -- Must be installed and available in your PATH. Sentinel uses Git for version tracking, the dashboard's git operations panel, and hot-reload change detection.

### Supported platforms

| Environment | Release package | Interfaces |
| --- | --- | --- |
| Linux x64 | `linux_amd64` | CLI, harness, browser dashboard, desktop launcher |
| Linux ARM64 | `linux_arm64` | CLI, harness, browser dashboard, desktop launcher |
| Windows Subsystem for Linux 2 (WSL2) x64 | `linux_amd64` | CLI, harness, browser dashboard |
| macOS on Apple Silicon | `darwin_arm64` | CLI, harness, browser dashboard, desktop launcher |

Native Windows support is retired across Sentinel, including the CLI, harness, and desktop launcher. On Windows x64, open a WSL2 Linux shell and follow the Linux x64 instructions. Open the dashboard in your browser. Intel Macs are outside the supported release matrix.

**Not required for core orchestration:**
- No Docker, no container runtime.
- No database server (SQLite is embedded).
- No message broker (triggers are built in).
- No language runtime (Lua VM is embedded in the binary).

Docker is required for optional managed stacks (WordPress `--wp-central`, ccms Graphile, managed RAG).

---

## Quick Start (5 minutes)

This walkthrough takes you from zero to a running Sentinel instance with an executed flow. Every step explains what is happening and why.

### 1. Get the Binary

Check the [release assets](https://github.com/ndx-au/sentinel/releases) for your platform. The published `v0.5.0` release contains Linux x64 archives. If an archive for your platform is unavailable, build from source. On WSL2 x64, use the Linux x64 archive or run the build inside WSL2.

From a Sentinel source checkout, with the Go version specified in `go.mod`, a C compiler, Python 3, and Node.js with npm:

```bash
./build.sh
alias sentinel="$PWD/sndev"
```

The alias makes the development binary available as `sentinel` for the rest of the walkthrough in the same shell. With a downloaded archive, use its `sndev` binary for the walkthrough.

### 2. Initialize a New Project

```bash
mkdir my-project && cd my-project && git init
sentinel -p "$PWD" sre init
```

**What this does:** The `init` command runs at the repository root (current working directory). It creates two categories of files:

**Repo-level files** (written to cwd, skipped if they already exist):
- `CLAUDE.md` -- AI assistant orientation for the project.
- `.claude/skills/` -- built-in SRE guidance skills.
- `.gitignore` -- Ignores `.sentinel/` and `_data/` directories.
- `.gitattributes` -- Line ending normalization.

**SRE-level files** (written to the path specified by `-p`/`--project`, defaults to `.`):
- `sentinel.yaml` -- The project manifest. Contains the project name, description, and version. This file is git-tracked and defines your project's identity.
- `.sentinel/config.json` -- Machine-local configuration (API port, log level, TLS configuration). This is gitignored because it varies per deployment.
- `.sentinel/harness.env.example` and `.env.example` -- operator env templates.
- `.sentinel/vault.db` -- The encrypted secret vault (created at init if a passphrase is set, otherwise on first secret write).
- No kits unless you pass `--starter-kits`, `--with-bundle`, `--with-kit`, `--wp-central`, or `--wp-edge`. The `core` bundle from sre-init includes kits such as `sn.core-agent/`.
- Optional WordPress profiles: `sentinel sre init --wp-central` installs `sn.wp-central/` and `sn.wp-preview/`. `sentinel sre init --wp-edge` installs `sn.wp-edge/`. Profile flags skip the interactive wizard.
- Optional post-init provisioning: `sentinel sre init ... --with-kit acme.foo,acme.bar` and `sentinel sre init ... --with-bundle core,wp-central`.
- `sentinel sre init --wp-central` also seeds `docker-compose.wp-central.yaml` so a local managed WordPress stack can be started with `sentinel harness start --compose-up wp-central`.
- That development compose file uses floating `:latest` WordPress and MariaDB images and persists the WordPress stack under `./_data/wp-central/`.
- `sn.wp-central` also expects a dedicated WordPress ingress port. By default that is `8800`, configurable through `wp_central.port` in `sentinel.yaml` or `--wp-port` on the CLI.

For multi-SRE repos, use `-p` to place each SRE in a subfolder (for example `sentinel sre init -p central --wp-central`). Repo-level files are written once and shared across all SREs.

The [WordPress with sn.wp-central](/wordpress) guide covers installation, the integration user, Application Password generation, and vault configuration.

**Why two configuration files?** The `sentinel.yaml` file tracks shared project behavior, including the name, version, and feature flags. The `.sentinel/config.json` file stores configuration for each machine, including ports, TLS certificate paths, and marketplace credentials. This separation keeps secrets and machine details out of Git.

### 3. Start the Harness

```bash
sentinel harness start
# Or, if your SRE is in a subfolder:
# sentinel harness start -p ./my-project
```

**What happens at startup:**

1. The harness reads `sentinel.yaml` from the specified path to identify the project.
2. It loads `.sentinel/config.json` for machine-local configuration (including the port and logging).
3. It scans the SRE directory for kit directories (any folder matching the `{namespace}.{name}` pattern with a `kit.yaml` file).
4. For each discovered kit, it loads flows from `fl/`, registers connectors from `cn/`, loads modules from `md/`, and indexes forms from `fm/`.
5. It parses trigger definitions and schedules cron jobs, registers webhook endpoints, and subscribes to event channels.
6. It starts the HTTP API server on the configured port (default 8080). The process listens on all interfaces (`:8080`). Firewall unused exposure.
7. If `ws.enabled` is true, it starts the WebSocket bus for real-time event streaming.

A new project without kits reports zero kits and zero flows until you create or install some.

Example output:

```
Sentinel vX.Y.Z starting...
  Project: my-project
  API:     http://localhost:8080
  Kits:    0 loaded
  Flows:   0 registered
  Triggers: 0 active
Press Ctrl+C to stop
```

**Make sure that the harness responds:**

```bash
curl http://localhost:8080/hl
```

This hits the health endpoint (`/hl`) and returns a structured JSON response showing the status of all subsystems.

### 4. Start the Dashboard (Optional)

Open a second terminal:

```bash
sentinel dashboard start localhost:8080
```

**What this does:** The command starts a web UI on port 9090 and attaches it to the selected harness. The dashboard is a BFF (Backend For Frontend) proxy. It provides controls for flows, executions, kits, files, and monitoring. It communicates with the harness API.

You can also use the longer form:

```bash
sentinel dashboard start localhost:8080
```

Open your browser to `http://127.0.0.1:9090` to see the dashboard. The dashboard binds **loopback only** (`127.0.0.1`). Remote operators need a tunnel into that namespace.

![Operations console with the harness online and shortcuts to Flows and Executions](/img/dashboard-home-v1.webp)

The dashboard is optional. Everything it does can also be done through the REST API or CLI. It is useful for development, debugging, and demonstration.

Recent operator pages beyond flows include:
- `/storage` for S3-compatible storage points.
- `/backups` for scheduled PostgreSQL and folder backups.
- `/rag` for the retrieval control plane.

When Docker is available on the attached harness, the RAG page also offers `Enable Managed RAG`, which provisions and initializes the single harness-level RAG PostgreSQL stack automatically.

The RAG page now exposes the full operator path for retrieval setup:
- Select the PostgreSQL connection for the RAG store.
- Select an explicit embedding provider from configured AI providers that support embeddings.
- Choose the embedding model, task type, dimensions, and batch size.
- Configure watch folders for text and multimodal ingestion.

For multimodal retrieval, operators typically:
1. Configure a provider such as Gemini on the `/agents` page with a valid API key or secret.
2. Make sure that the provider shows embedding capability and a configured secret.
3. Select that provider in `/rag` as the `Embedding Provider`.
4. Choose the embedding model and initialize or backfill the corpus.

### 5. Create a Kit and Your First Flow

Default init does not install kits. Create a kit, then add a flow:

```bash
sentinel sre kit new acme.main --desc "Main automation kit"
```

Create `acme.main/fl/hello.lua` with the following content:

```lua
-- hello.lua: A simple greeting flow
-- This flow demonstrates the basic lifecycle functions.

function setup()
    -- setup() runs first. Use it for initialization.
    -- It is optional -- you can omit it entirely.
    ctx.log("info", "Setting up hello flow")
end

function main(params)
    -- main(params) is where your logic lives.
    -- The ctx global provides logging, secrets, execution metadata, and more.
    -- The params argument is a Lua table containing trigger data passed to this execution.
    ctx.log("info", "Hello from Sentinel!")

    -- Access trigger parameters (passed as the params argument to main)
    local name = (params and params.name) or "World"

    -- Return a value -- it will be serialized to JSON and stored with the execution
    return { message = "Hello, " .. name .. "!", timestamp = sn.time.now() }
end

function cleanup()
    -- cleanup() runs after main() completes, whether it succeeded or failed.
    -- Use it to release resources, close connections, etc.
    ctx.log("info", "Cleaning up hello flow")
end

function failed(err)
    -- failed(err) runs ONLY if main() throws an error.
    -- Use it for error-specific handling (alerts, rollback, etc.).
    ctx.log("error", "Hello flow failed: " .. err)
end
```

If hot-reload is enabled in your `sentinel.yaml` (it is by default for new projects), the harness will detect the new file automatically. Otherwise, restart the harness.

### 6. Execute the Flow

**Through the REST API:**

```bash
curl -X POST http://localhost:8080/fl/acme.main/hello/run \
  -H "Content-Type: application/json" \
  -d '{"name": "Alice"}'
```

The canonical HTTP path is `/fl/{ns}.{name}/{flow}`. The colon form `acme-main:hello` is a legacy alias.

The response will include an execution ID:

```json
{"ok": true, "eid": "exec_abc123", "fid": "acme-main:hello", "st": "completed"}
```

**Through the Dashboard:**

1. Open `http://127.0.0.1:9090`.
2. Navigate to the Flows section.
3. Find `acme.main/hello` (internal ID `acme-main:hello`).
4. Open the flow.
5. Click **Run** on the flow editor toolbar.

![Flows page with hello selected and the flow ID acme-main:hello in the inspector](/img/flows-hello-inspector-v1.webp)

![Flow editor toolbar for hello.lua with the Run button](/img/flow-editor-run-v1.webp)

### 7. View Execution Results

**Through the REST API:**

```bash
# Get execution details
curl http://localhost:8080/ex/exec_abc123

# Stream execution logs (Server-Sent Events)
curl http://localhost:8080/ex/exec_abc123/lg
```

**Through the Dashboard:**

Click the execution in the Executions panel. The inspector shows the status and timing. **Open Logs** shows the log lines for that run.

![Executions ledger with the hello run selected and a success status in the inspector](/img/execution-success-v1.webp)

---

## Core Concepts Deep Dive

Now that you have a running instance, let us explore each concept in detail.

### Flows

A flow is an executable Lua script that performs work. Flows are the fundamental unit of logic in Sentinel.

**Lifecycle functions:**

Registration requires `setup`, `main`, and `cleanup`. `failed` and `timeout` are optional:

| Function | When It Runs | Required? | Typical Use |
|----------|-------------|-----------|-------------|
| `setup()` | First, before main | Yes | Initialize state, validate preconditions, acquire resources |
| `main()` | After setup | Yes | Core business logic |
| `cleanup()` | Last, after success or failure | Yes | Release resources, send completion notifications |
| `failed(err)` | If setup or main errors | No | Error alerting, rollback, incident logging |
| `timeout()` | If the execution deadline is reached | No | Deadline-specific cleanup |

The execution order is: `setup()` then `main()` then `cleanup()`. If setup or main throws an error, `failed(err)` runs before `cleanup()`.

**The `ctx` global:**

Inside every flow, you have access to the `ctx` global object. It provides:

```lua
ctx.log(level, message)     -- Log a message ("info", "warn", "error", "debug")
ctx.get(key)                -- Reserved (not yet wired — always returns nil)
ctx.set(key, value)         -- Reserved (not yet wired — no-op)
ctx.secret(name)            -- Retrieve an encrypted secret from the vault
ctx.params                  -- Parsed request fields (webhook/manual triggers)
ctx.req                     -- HTTP request metadata (webhook/manual triggers)
ctx.execution_id            -- The unique ID of this execution
ctx.trigger_type            -- How this flow was triggered ("manual", "cron", "webhook", etc.)
```

**Sandbox restrictions:**

Flows run in a sandboxed Lua VM. The `os` library is not loaded. You cannot spawn processes. Filesystem access goes through `ctx.fs` and is subject to FS Control (rooted paths, approvals). Other external interaction goes through `sn.*` APIs. See [Security readiness](/security-readiness).

**Auto-discovery:**

Flows are discovered automatically from `fl/` directories inside kits. The flow ID is derived from the kit directory and filename:

```
acme.main/fl/hello.lua          --> HTTP /fl/acme.main/hello  (internal ID acme-main:hello)
acme.billing/fl/invoice.lua     --> HTTP /fl/acme.billing/invoice (internal ID acme-billing:invoice)
```

You do not need to register flows in `kit.yaml` or any configuration file. Just create the `.lua` file in the right directory.

### Kits

A kit is a self-contained directory that groups related logic, data, and UI together.

**Naming convention:**

Kit directories follow the `{namespace}.{name}` pattern:
- `sn.core-agent` -- namespace "sn" (Sentinel built-in), name "core-agent".
- `acme.billing` -- namespace "acme" (your organization), name "billing".
- `acme.notifications` -- namespace "acme", name "notifications".

The namespace helps avoid naming collisions when combining kits from different sources (your own, the marketplace, third parties).

**Directory structure:**

```
acme.billing/
  kit.yaml           # Kit manifest (name, description, version, dependencies)
  fl/                # Flows -- Lua scripts that do work
    invoice.lua
    invoice.lua.md   # Skill twin (auto-generated, AI context)
    payment.lua
    payment.lua.md
  cn/                # Connectors -- reusable service wrappers
    stripe.lua
  md/                # Modules -- shared Lua libraries
    currency.lua
  fm/                # Forms -- YAML-defined web forms
    new-invoice.yaml
  pg/                # Pages -- YAML-defined web UI pages
    dashboard.yaml
  tp/                # Go HTML templates (kit pages / fcms render)
    home.gohtml
  pb/                # Public assets (CSS, JS, images)
    styles.css
  dd/                # Data definitions (SQL schema for kit SQLite)
    schema.sql
```

Not every kit needs every subdirectory. A minimal kit is just a `kit.yaml` and one flow in `fl/`. The kit.yaml manifest looks like:

```yaml
name: billing
namespace: acme
description: Invoice and payment processing workflows
version: 1.0.0
```

Flows are auto-discovered from `fl/` -- you do NOT list them in kit.yaml.

### Triggers

Triggers define when and how a flow executes. There are five types:

**Cron triggers** run flows on a schedule using standard cron expressions:

```
Schedule: "0 2 * * *"  (daily at 2:00 AM)
Schedule: "*/5 * * * *" (every 5 minutes)
Schedule: "0 9 * * MON" (every Monday at 9:00 AM)
```

**Webhook triggers** expose an HTTP endpoint that external services can POST to. When Stripe, GitHub, or any service sends a webhook, Sentinel receives it and executes the linked flow with the payload as parameters:

```
Endpoint: /wh/stripe-payment
Method:   POST
Auth:     HMAC signature verification
```

**Event triggers** listen for internal events emitted by other flows. This enables flow-to-flow communication and event-driven architectures:

```
Pattern: "order.created"    (exact match)
Pattern: "order.*"          (wildcard -- any order event)
```

**Manual triggers** are the simplest: you call the API or click Run in the dashboard. Every flow supports manual execution regardless of other triggers.

**Form triggers** execute a flow when a user submits a web form defined in the kit's `fm/` directory.

### Executions

An execution is a single run of a flow. Every time a flow runs (whether by cron, webhook, manual invocation, or any other trigger), Sentinel creates an execution record with a unique ID.

**Execution lifecycle:**

```
queued --> running --> completed
                  \-> failed
```

**What gets tracked:**
- **Execution ID** -- unique identifier (for example `exec_abc123`).
- **Flow ID** -- which flow ran (for example `sn-core-agent:hello`).
- **Status** -- `queued`, `running`, `completed`, or `failed`.
- **Start time** and **end time**.
- **Trigger type** -- what caused the execution (manual, cron, webhook, event, form).
- **Logs** -- all `ctx.log()` output, stored and streamable through SSE.
- **Return value** -- whatever `main()` returned, serialized to JSON.
- **Error** -- if failed, the error message.

Executions are stored in the SQLite state database at `.sentinel/state.db` and are queryable through the API.

### Secrets

Secrets are encrypted key-value pairs for storing sensitive data like API keys, passwords, and tokens.

**Storage:** Secrets live in `.sentinel/vault.db`, encrypted with AES-256-GCM. This file is gitignored -- secrets never enter version control.

**Setting secrets:**

```bash
# Via CLI
sentinel sre secret set stripe_api_key sk-live-abc123

# Via API
curl -X POST http://localhost:8080/sc/stripe_api_key \
  -H "Content-Type: application/json" \
  -d '{"value": "sk-live-abc123"}'
```

**Using secrets in flows:**

```lua
function main(params)
    local api_key = ctx.secret("stripe_api_key")
    -- Use the key for API calls
    local resp = sn.http.post("https://api.stripe.com/v1/charges", {
        headers = { Authorization = "Bearer " .. api_key },
        body = sn.json.enc({ amount = 2000, currency = "usd" })
    })
    return { status = resp.status }
end
```

### The Lua API

Inside flows, you have access to a rich set of APIs through the `ctx` and `sn` global namespaces:

| Namespace | Purpose | Examples |
|-----------|---------|---------|
| `ctx.*` | Execution context | `ctx.log()`, `ctx.secret()`, `ctx.params`, `ctx.req`, `ctx.execution_id` |
| `sn.http.*` | HTTP client | `sn.http.get(url, opts)`, `sn.http.post(url, opts)`, `sn.http.put()`, `sn.http.delete()` |
| `sn.ws.*` | WebSocket bus | `sn.ws.broadcast(channel, data)`, `sn.ws.send(client, data)` |
| `sn.db.*` | Kit-scoped SQLite | `sn.db.query(sql, params)`, `sn.db.exec(sql, params)` |
| `sn.json.*` | JSON encoding/decoding | `sn.json.enc(table)`, `sn.json.dec(string)` |
| `sn.crypto.*` | Cryptography | `sn.crypto.hmac(alg, key, data)`, `sn.crypto.sha256(data)` |
| `sn.time.*` | Time utilities | `sn.time.now()`, `sn.time.format()` |
| `sn.cms.*` | CMS content access | `sn.cms.get(slug)`, `sn.cms.list(prefix?)` |
| `sn.sleep(n)` | Pause execution | `sn.sleep(5)` -- sleep 5 seconds (max 300) |
| `sn.md.*` | Built-in modules | AI helpers, session management, routing |
| `sn.cn.*` | Built-in connectors | `sn.cn.sn.http.exec`, `sn.cn.sn.smtp.exec`, `sn.cn.sn.file.exec` |
| `sentinel.emit()` | Event emission | `sentinel.emit("order.created", {id = 123})` |

See the [Lua API Reference](/lua-api) for complete documentation of every function.

### Skill Twins

Every code file in a kit automatically gets a paired `.md` file called a "skill twin." For example:

| Code File | Skill Twin |
|-----------|-----------|
| `fl/invoice.lua` | `fl/invoice.lua.md` |
| `cn/stripe.lua` | `cn/stripe.lua.md` |
| `kit.yaml` | `kit.yaml.md` |
| `fm/contact.yaml` | `fm/contact.yaml.md` |

**Why do skill twins exist?** Skill twins give AI agents persistent context about the code. They describe its purpose, design decisions, use, dependencies, and limits. Before an agent edits `invoice.lua`, it can read `invoice.lua.md`.

When you create a code file, Sentinel generates a skill twin from a template. You can add context to the skill twin. Git tracks skill twins with their code.

---

## Directory Structure

After running `sentinel sre init`, your project looks like this (1:1 mode where repo root = SRE root):

```
repo-root/                          # Git repository root (where init runs)
  CLAUDE.md                         # AI assistant orientation (repo-level)
  .claude/skills/                   # SRE guidance skills (repo-level)
  .gitignore                        # Ignores .sentinel/ and _data/ (repo-level)
  .gitattributes                    # Line ending normalization (repo-level)

  sentinel.yaml                     # Project manifest (SRE-level, git-tracked)
                                    #   - name, description, version
                                    #   - git settings, hot-reload toggle
  .sentinel/                        # Machine-local state (gitignored)
    config.json                     #   - API port, log level, TLS settings
    vault.db                        #   - Encrypted secret storage (AES-256-GCM)
    state.db                        #   - Execution history, logs, audit trail
    cms.db                          #   - Markdown parse cache (bbolt; see /sentinel-directory)
    certs/                          #   - TLS certificates (if configured)
    data/
      uploads/                      #   - Form file uploads
      acme.main.db                  #   - Per-kit SQLite ({ns}.{name}.db)

  acme.main/                        # A kit you create (none are installed by default)
    kit.yaml                        #   Kit manifest
    kit.yaml.md                     #   Skill twin for manifest
    fl/                             #   Flows directory
      hello.lua                     #     Example flow
      hello.lua.md                  #     Skill twin for the flow
    cn/                             #   Connectors directory (reusable service wrappers)
    md/                             #   Modules directory (shared Lua libraries)
    fm/                             #   Forms directory (YAML form definitions)
    pg/                             #   Pages directory (web UI definitions)
    pb/                             #   Public assets (CSS, JS, images)
    tp/                             #   Go HTML templates
    dd/                             #   Data definitions (SQL schema)
```

For a **multi-SRE repo** (for example `sentinel sre init -p central --wp-central` then `sentinel sre init -p edge --wp-edge`):

```
repo-root/                          # Shared repo root
  CLAUDE.md                         # Repo-level (written once)
  .claude/skills/                   # Repo-level (written once)
  .gitignore                        # Repo-level (written once)
  .gitattributes                    # Repo-level (written once)

  central/                          # First SRE
    sentinel.yaml
    .sentinel/
    sn.wp-central/

  edge/                             # Second SRE
    sentinel.yaml
    .sentinel/
    sn.wp-edge/
```

Key observations:
- Repo-level files (CLAUDE.md, .gitignore, .gitattributes, .claude/skills/) live at the git repository root and are shared across all SREs in the repo. They are only written if they do not already exist.
- SRE-level files (sentinel.yaml, .sentinel/, kits) live in the SRE path specified by `-p` (defaults to `.` for 1:1 mode).
- Everything under `.sentinel/` is gitignored. It contains databases, secrets, and machine-specific configuration.
- Everything else is git-tracked. Your flows, kit manifests, forms, pages, and skill twins all live in version control.
- Kit directories are flat at the SRE root. There is no nested hierarchy -- kits sit side by side.
- Flow auto-discovery means you never need to register a flow anywhere. Just put a `.lua` file in a kit's `fl/` directory.

---

## Common First Tasks

### Create a New Kit

```bash
sentinel sre kit new acme.billing --desc "Billing and invoicing workflows"
```

This creates the `acme.billing/` directory with a `kit.yaml` manifest and the standard subdirectory structure. You can then start adding flows to `acme.billing/fl/`.

### Add a Cron-Triggered Flow

Create `acme.main/fl/daily-report.lua`:

```lua
triggers = {
    cron("0 8 * * *"),
}

function setup()
end

function main(params)
    ctx.log("info", "Generating daily report...")

    -- Query your kit database for today's data
    local rows = sn.db.query("SELECT count(*) as total FROM orders WHERE date = ?", {sn.time.now()})
    ctx.log("info", "Orders today: " .. rows[1].total)

    -- Send the report via HTTP
    local token = ctx.secret("slack_webhook_url")
    sn.http.post(token, {
        body = sn.json.enc({
            text = "Daily report: " .. rows[1].total .. " orders processed"
        })
    })

    return { orders = rows[1].total }
end

function cleanup()
end
```

Cron expressions are 5-field (`Minute Hour Dom Month Dow`). The `triggers = {}` table is parsed at load time. Do not call `cron()` inside `setup()`.

### Set Up a Webhook Receiver

Create `acme.main/fl/github-webhook.lua`:

```lua
triggers = {
    webhook("github"),
}

function setup()
end

function main(params)
    local event_type = params.event
    local payload = params.payload and sn.json.dec(params.payload)

    ctx.log("info", "GitHub event received: " .. (event_type or "unknown"))

    if event_type == "push" then
        ctx.log("info", "Push to " .. (payload.ref or "unknown branch"))
        -- Trigger a deployment, send a notification, etc.
    end

    return { ok = true, event = event_type }
end

function cleanup()
end
```

Register the webhook endpoint and test it:

```bash
# Test locally
curl -X POST http://localhost:8080/wh/github \
  -H "Content-Type: application/json" \
  -d '{"event": "push", "payload": {"ref": "refs/heads/main"}}'
```

### Create a Web Form

1. Define the form in `acme.main/fm/feedback.yaml`:

```yaml
name: feedback
stub: kf.acme.main.feedback
fields:
  - name: email
    type: email
    label: Your Email
    required: true
  - name: rating
    type: select
    label: How would you rate us?
    options: ["Excellent", "Good", "Fair", "Poor"]
    required: true
  - name: comments
    type: textarea
    label: Additional Comments
    required: false
```

2. Create a flow that handles submissions in `acme.main/fl/feedback-handler.lua`:

```lua
function setup()
end

function main(params)
    local email = ctx.fm.kf.acme.main.feedback.email
    local rating = ctx.fm.kf.acme.main.feedback.rating
    local comments = ctx.fm.kf.acme.main.feedback.comments

    ctx.log("info", "Feedback received from " .. (email or "unknown"))

    -- Store in kit database
    sn.db.exec(
        "INSERT INTO feedback (email, rating, comments, created_at) VALUES (?, ?, ?, ?)",
        {email, rating, comments, sn.time.now()}
    )

    return { ok = true, message = "Thank you for your feedback!" }
end

function cleanup()
end
```

3. Access the form at `http://localhost:8080/kt/acme/main/fm/feedback`.

---

## Next Steps

Use this table to select the next guide for your task:

| Goal | Read This |
|------|-----------|
| Learn the complete Lua API available inside flows | [Lua API Reference](/lua-api) |
| Build complex kits with forms, pages, and databases | [Kit Development Guide](/kit-development) |
| Master workflow patterns (webhooks, events, error handling) | [Workflows and Patterns](/workflows-and-patterns) |
| Understand all HTTP API endpoints for integration | [HTTP API Reference](/api-reference) |
| Configure security, TLS, and production deployment | [Configuration Guide](/configuration-guide) and [Security readiness](/security-readiness) |
| Deploy to production with Cloudflare and Caddy | [Edge Deployment Guide](/edge-deployment) |
| Learn all CLI commands and flags | [CLI Reference](/cli-reference) |
| Set up automated testing and probes | [Adversarial Testing](/adversarial-testing) |
| Configure S3-compatible object storage | [Storage Points](/storage) |
| Install marketplace kits and manage licenses | [Licensing and Marketplace](/licensing) |
| Troubleshoot common issues | [Troubleshooting and FAQ](/troubleshooting-faq) |

---

## Architecture Diagram

```
                     Users / API Clients / AI Agents
                                  |
                                  v
                  +-------------------------------+
                  |       Dashboard UI            |
                  |    http://127.0.0.1:9090      |
                  |   (loopback BFF process)      |
                  +---------------+---------------+
                                  |
                             REST API
                                  |
                                  v
+----------------------------------------------------------------+
|                      Harness (Go binary)                        |
|                     http://localhost:8080                       |
|----------------------------------------------------------------|
|                                                                |
|  +--------------+  +------------------+  +------------------+  |
|  | Lua VM       |  | Trigger Engine   |  | Secret Vault     |  |
|  | - sandboxed  |  | - cron scheduler |  | - AES-256-GCM    |  |
|  | - per-flow   |  | - webhook server |  | - vault.db       |  |
|  | - pooled     |  | - event bus      |  +------------------+  |
|  +--------------+  | - form handler   |                        |
|                    +------------------+  +------------------+  |
|  +--------------+                        | Kit System       |  |
|  | State DB     |  +------------------+  | - auto-discovery |  |
|  | - SQLite     |  | WebSocket Bus    |  | - per-kit DB     |  |
|  | - executions |  | - real-time push |  | - hot-reload     |  |
|  | - logs       |  | - SSE fallback   |  +------------------+  |
|  | - audit      |  +------------------+                        |
|  +--------------+                        +------------------+  |
|                                          | Content Cache    |  |
|                                          | - CMS (bbolt)   |  |
|                                          +------------------+  |
+----------------------------------------------------------------+
                                  |
                    SRE Directory (git-tracked folder)
                                  |
              +-------------------+-------------------+
              |                   |                   |
         acme.main/         acme.billing/       acme.blog/
         kit.yaml            kit.yaml            kit.yaml
         fl/ cn/ md/         fl/ cn/ md/         fl/ md/ pg/
         fm/ pg/ pb/         fm/                 fm/ pb/
```

**1:1 deployment model:** One harness instance serves exactly one SRE. If you need to run multiple projects, run multiple harness instances on different ports. This keeps things simple, isolated, and easy to reason about.

---

## Getting Help

- **Health check** -- `curl http://localhost:8080/hl` returns a structured status of all subsystems.
- **CLI help** -- `sentinel --help` or `sentinel [command] --help` for any subcommand.
- **Real-time logs** -- View in the dashboard or stream through `curl http://localhost:8080/ex/{id}/lg`.
- **System specs** -- Machine-readable YAML files live in the harness repo (`github.com/ndx-au/sentinel`, directory `system-specs/`). They are not in this docs tree.
- **Troubleshooting** -- See [Troubleshooting and FAQ](/troubleshooting-faq) for common issues and solutions.
- **Documentation hub** -- Return to the [Documentation Index](/index) for the full list of guides.

---

Select a guide from the Next Steps table. The [Documentation Index](/index) lists all guides.
