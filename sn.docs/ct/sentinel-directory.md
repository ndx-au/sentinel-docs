---
title: "The `.sentinel/` Directory"
description: "Reference for local harness files, their storage engines, dependencies, backups, and proposed changes."
type: Reference
tags: [configuration]
status: stable
---

<!-- ndx-ste-mode: description -->

# The `.sentinel/` Directory

Machine-local harness state for one SRE. **Gitignored** (see repo `.gitignore`). Do not commit secrets, databases, or uploads.

Paths below assume default `data_dir: ".sentinel"` in configuration (see `system-specs/config.yaml`). Override with `SENTINEL_DATA_DIR` or `data_dir` in `.sentinel/config.json` — all `{data_dir}/…` paths move with it.

**Separate from SRE `.sentinel/`:** the dashboard CLI uses `~/.sentinel/dashboard.db` and `~/.sentinel/dashboard-{port}.pid` (loopback bind `127.0.0.1:9090`) for operator-console metadata. Marketplace login tokens live in the SRE path `{sre-root}/.sentinel/auth.json`.

---

## Layout (default)

```
{sre-root}/.sentinel/
  config.json              # Harness infra config (required)
  auth.json                # Project-scoped SKM tokens (not ~/.sentinel/auth.json)
  state.db                 # Harness state SQLite (+ optional SQLCipher)
  control.db               # Control v2 durable intent/execution ledger (SQLite; Companion + Server)
  control.db.lock          # Sibling lock file for control.db (avoids macOS/BSD flock/fcntl SQLITE_BUSY)
  control.json             # Optional Control v2 C3 approval policy (HMAC key + C3 flow list)
  vault.db                 # Secrets SQLite (created when vault passphrase set)
  cms.db                   # Markdown parse cache (bbolt) — rename to md-cache.db proposed
  harness-{port}.pid       # Daemon PID (per API port)
  snlite.lock              # Companion single-instance lock file (0600)
  identity.lock            # Companion license identity lock file (0600)
  marketplace-instance.json
  crash/                   # Safety / crash artifacts
  certs/                   # TLS material (if tls.enabled)
  pub-keys/                # Dashboard Ed25519 public keys for /hl auth
  git-deploy-key           # Optional deploy key material
  git-keys/                # Additional git SSH keys
  docker-templates/        # Seeded compose templates (from embedded assets)
  archive/                 # Rotated DB archives (logging.rotation.archive_path)
  backups/                 # Backup manager artifact retention
  data/
    {ns}.{name}.db         # Per-kit SQLite (sn.db)
    pg_connections.json    # Postgres pool registry (URLs in vault)
    uploads/               # Form file uploads
  cache/
    responses/             # Form static response cache
```

The repository root can also contain **`storage-points.local.json`** (gitignored). This file stores S3 endpoint definitions for backups and CMS. It is outside `.sentinel/`.

---

## File reference

| Path | Engine / format | Created by | Purpose | Depends on | Restore / notes |
|------|-----------------|------------|---------|------------|-----------------|
| **config.json** | JSON | `sentinel sre init`, first harness start | `api.port`, tokens, TLS, `log`, `logging.rotation`, marketplace, smtp, ip_filters, mcp, `data_dir`, websocket | Harness, dashboard (read/write some keys) | Back up manually. No auto-rebuild. Wrong edit can block startup. |
| **auth.json** | JSON | `sentinel login` | Project-scoped marketplace tokens | `sentinel login` / `logout` / `register` | Gitignored. Not `~/.sentinel/auth.json`. |
| **state.db** | SQLite + WAL. Optional **SQLCipher** | `init`, harness start | Executions, logs index, triggers metadata, backup plans/runs, storage rows, and other state. RAG tables (`sentinel_rag_*`) remain. Built-in AI is on hold. | Core harness, backup manager, RAG | `/bk` file backup. `encrypt_db` needs passphrase. **Do not Litestream** (sn2 policy). |
| **control.db** | SQLite (`0600`, `O_NOFOLLOW`) | First `/v2/*` start (Server & Companion) | Durable Control v2 intent-before-dispatch ledger, idempotency receipts, and consumed C3 approval records | `internal/control`, `/v2/*` | Paired with sibling `control.db.lock` to avoid macOS/BSD flock/fcntl `SQLITE_BUSY`. Back up cleanly; do not share across hosts. |
| **control.json** | JSON (`0600`) | Operator / test provisioning | Optional Control v2 approval policy (`key` >= 32 bytes HMAC key, `c3` flow allowlist requiring approval envelopes) | `internal/control`, `POST /v2/operations` | Keep mode `0600`. Missing/invalid keys fail C3 approval checks closed (`DENIED`). |
| **vault.db** | SQLite + WAL. **AES-256-GCM values** | `init` (if passphrase), first secret write | Encrypted secrets, including opaque flow secrets and Postgres URLs | Vault API `/sc`, `sn.secret.ref`, pgmanager | File backup. Wrong passphrase = empty DB appearance. Not SQLCipher file encryption. |
| **cms.db** | **bbolt** | `init`, harness start (`OpenContentCache`) | Derived fcms content and render cache. The filename `cms.db` is historical. | `internal/cms` builder, watcher, `/fcms` handlers | Safe to delete. The next start rebuilds the cache from kit `ct/` Markdown. |
| **harness-{port}.pid** | text | `sentinel harness start --daemon` | CLI/service discovery (`sentinel ps`, stop) | Process management only | Regenerated. Safe to remove if process dead. |
| **marketplace-instance.json** | JSON | First occupy / marketplace use | Stable Ed25519 instance identity for SKM | `internal/marketplace` | Do not delete casually if licensed instance bound to ID. |
| **crash/** | files | Safety subsystem on panic | Last-known crash context for debugging | `internal/safety` | Optional retention cleanup. |
| **certs/** | PEM | TLS enable / `sentinel` PKI helpers | CA + server certs for HTTPS harness | TLS listeners | Regenerable. Protect private keys. |
| **pub-keys/** | PEM/text | Dashboard key registration | Verify dashboard `X-Sn-Sig` to harness | Dashboard attach | Re-register from dashboard if lost. |
| **git-deploy-key** | SSH private key | Git sync setup | Deploy key for `sentinel.yaml` git configuration | `internal/git` | Regenerate through git tooling. Permissions 0600. |
| **git-keys/** | SSH keys | Optional multi-key git | Extra git remotes | Git subsystem | Same as deploy key. |
| **docker-templates/** | YAML/files | Dashboard seed on attach | Local copies of embedded Docker stacks | Docker handlers | Safe to re-seed from harness. |
| **archive/** | `.db` snapshots | Log rotation configuration | Archived DB copies per `logging.rotation.archive_path` | Configuration `logging.rotation.archive_path` | Optional git sync if `include_backups` in sentinel.yaml git configuration. |
| **backups/** | Archives and dumps, including tar.gz | Backup manager runs | Local retention before optional upload to storage points | `/bk` API, cron plans | Can re-download from object storage if uploaded. |
| **data/{ns}.{name}.db** | SQLite + WAL | Kit first DB use / schema apply | Kit-isolated `sn.db.*` data | Kit flows, `KitDatabaseManager` | Kit backup through `/bk` or care plans. **Litestream candidate (sn2, edge only)**. |
| **data/pg_connections.json** | JSON | Dashboard / API add connection | Names + vault secret refs for Postgres pools | `sn.db.open(name)`, pgmanager | Recreate from dashboard. Secrets in vault. |
| **data/uploads/** | binary | Form submissions | Uploaded files (`fm.{uuid}…`) | Forms system | Orphan risk if DB rows deleted without cleanup. |
| **cache/responses/** | files | Form static cache | Cached form responses (TTL) | Forms `static-cache-ttl` | Safe to purge. Regenerates. |

---

## `cms.db` vs future flat-file CMS

Today **`cms.db` is only a markdown parse cache** (bbolt buckets: kit → slug → JSON `CacheEntry`). Source of truth remains git-tracked `ct/` Markdown content trees. The harness rebuilds cache through `BuildCache` on startup and invalidates on file watch.

A future **flat-file CMS** (fast, git-native pages) is a separate proposal:

- The proposal can reduce reliance on this cache or replace its index filename.
- Renaming to **`md-cache.db`** clarifies ops/backups and avoids implying “CMS database” stores authoritative content.

---

## Renaming `cms.db` → `md-cache.db`

**Effort: small–medium** (~15–25 touch points, one migration hook).

| Area | Change |
|------|--------|
| `internal/app/app.go` | Open `md-cache.db`. On start, `rename` `cms.db` → `md-cache.db` if old exists |
| `cmd/sentinel/commands/init.go` | Create `md-cache.db` |
| Dashboard backups UI / `backups.js` | Preset path |
| Docs, `sn2/`, `system-specs/file-structure.yaml` | Text |
| Tests | Temp paths in `cms` package tests |

No on-disk format change (still bbolt). Existing installs need **one-time migration** on harness start.

---

## Documentation gaps (historical)

| Source | Coverage |
|--------|----------|
| `docs/00-GETTING-STARTED.md` | Partial tree. Labels `cms.db` as “CMS cache/index” |
| `system-specs/file-structure.yaml` | Incomplete `.sentinel/` (missing entries including cms.db, the pid pattern, marketplace, and crash) |
| `sn2/persistence-tiers.md` | Tier summary only |
| **This doc** | Intended inventory — update when adding new artifacts |

When adding a new file under `.sentinel/`, update this document and `system-specs/file-structure.yaml` in the same change.

---

## Related

- [04-CONFIGURATION-GUIDE.md](/configuration-guide) — `config.json` schema.
- [11-STORAGE.md](/storage) — storage points and backups.
- [sn2/persistence-tiers.md](https://github.com/ndx-au/sentinel/blob/main/sn2/persistence-tiers.md) — SQLCipher / Litestream policy.
- `.claude/skills/sn-go-security/SKILL.md` — vault vs state encryption.
