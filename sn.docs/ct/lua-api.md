---
title: "Lua API Reference"
description: "Reference for the NDX Sentinel unified Lua runtime, flow contract, declarative sidecars, sn.* capabilities, opaque secrets, and deterministic tests."
type: Reference
tags: [lua-api]
status: stable
---

<!-- ndx-ste-mode: description -->

# Lua API Reference

NDX Sentinel executes Lua flows inside a single shared runtime (`flowcatalog`, `flowrun`, `capabilities`, and `flowtest`).
Both NDX Sentinel Server (`snprod`, `sndev`) and NDX Sentinel Companion (`snlite`, `snlitedev`) execute identical Lua flows and identical tests.

## Flow contract

Every flow file under `fl/<name>.lua` returns one function that receives a data-only `ctx` table:

```lua
return function(ctx)
  local helper = require("helper")
  sn.log.info("running flow " .. ctx.flow)
  return {
    ok = true,
    greeting = helper.greet(ctx.input.name),
  }
end
```

NDX Sentinel removes legacy `setup()`, `main()`, and `cleanup()` hooks.
Host code owns transaction rollback (`sn.db.transaction`), execution timeouts, and concurrency slots.

### The `ctx` table

`ctx` carries invocation data only.
`ctx` never exposes capabilities or secrets.

| Field | Type | Description |
| --- | --- | --- |
| `ctx.id` | string | Unique invocation ID |
| `ctx.flow` | string | Canonical flow ID (`ns-kit:flow`) |
| `ctx.kit` | string | Owning kit name (`ns.kit`) |
| `ctx.input` | table | Normalized JSON input from manual calls, triggers, or form submissions |
| `ctx.trigger` | table | Trigger metadata (`type`, `name`, `id`) |
| `ctx.meta` | table | Request metadata (`request_id`, `started_at`, `attempt`) |

## Declarative sidecars (`fl/<name>.yaml`)

Manual flows need zero sidecar files.
Create an optional `fl/<name>.yaml` file next to `fl/<name>.lua` to declare triggers, limits, input schemas, or required capabilities:

```yaml
name: record-quote
description: Record a supplier quote from a kit form submission.
triggers:
  - type: event
    topic: kf.acme.quotes.quote
limits:
  timeout: 10s
  output_bytes: 262144
requires:
  - db
  - kv
  - event
```

Shorthand trigger entries (`cron: "*/5 * * * *"`, `event: "kf.acme.quotes.quote"`, `webhook: "/hooks/quote"`) are also valid.
NDX Sentinel executes zero Lua instructions during flow discovery, listing, validation, trigger registration, and reload.

## Libraries and `require()`

Place reusable kit Lua modules in `<kit>/lib/*.lua` and cross-kit modules in `shared/*.lua`.
Each module returns a table or function:

```lua
-- acme.quotes/lib/helper.lua
return {
  greet = function(name)
    return "hello " .. tostring(name or "world")
  end,
}
```

Call `require("helper")` for kit libraries and `require("shared.constants")` for project libraries.
NDX Sentinel compiles all flows and libraries once per immutable catalog generation into shared `*lua.FunctionProto` values.
Every invocation receives a fresh `LState` and its own module export table.
Legacy `cn/` and `md/` directories are retired.

## Sandbox boundaries

NDX Sentinel constructs each `LState` from an explicit allowlist.
The sandbox removes `load`, `loadstring`, `loadfile`, `dofile`, `os`, `io`, `debug`, `module`, `collectgarbage`, `setfenv`, `getfenv`, `newproxy`, and unrestricted `package` searchers.
Every nested `sn.flow.call()` runs in a fresh `LState` with inherited cancellation, earliest deadline, intersected authority, and decremented recursion depth.

## Structured errors

Capability failures raise immutable Go-backed error userdata.
Lua code can inspect errors inside `pcall()`:

```lua
local ok, err = pcall(sn.http.get, "https://blocked.example")
if not ok then
  sn.log.warn("blocked: " .. err.code .. " retryable=" .. tostring(err.retryable))
end
```

| Field | Type | Description |
| --- | --- | --- |
| `err.code` | string | Canonical machine code (`policy.denied`, `http.timeout`, `db.constraint`, `fs.not_found`) |
| `err.message` | string | Redacted diagnostic message |
| `err.retryable` | boolean | `true` for transient failures (`http.timeout`, `http.network`, `db.busy`) |

Error userdata protects its metatable (`__metatable = "protected"`), rejects mutation, and supports `tostring(err)` and string concatenation (`..`).

## Capability namespace (`sn.*`)

`sn.*` is the only capability namespace in NDX Sentinel.

### `sn.log`

Write bounded execution logs.
`sn.log.debug(msg)`, `sn.log.info(msg)`, `sn.log.warn(msg)`, `sn.log.error(msg)`, and `sn.log(msg)` (info level) enforce entry count and total byte budgets across parent and child calls.

### `sn.json`

Encode and decode bounded JSON values:

- `sn.json.encode(value)` — encodes tables, strings, numbers, booleans, and `sn.json.null`. Rejects functions, cycles, NaN/Inf, oversized payloads, and opaque userdata including `sn.secret.ref`.
- `sn.json.decode(text)` — decodes JSON text into Lua values and marks decoded arrays.
- `sn.json.null` — explicit JSON `null` sentinel.
- `sn.json.array(tbl)` — marks an empty table so `sn.json.encode` emits `[]` instead of `{}`.

### `sn.base64`

- `sn.base64.encode(text)` — standard Base64 encoding.
- `sn.base64.decode(text)` — strict Base64 decoding. Raises `codec.invalid` on malformed input.

### `sn.clock`

- `sn.clock.now()` — UTC RFC3339Nano timestamp string.
- `sn.clock.unix()` — integer Unix seconds.
- `sn.clock.unix_ms()` — integer Unix milliseconds.
- `sn.clock.sleep(ms)` — context-cancellable sleep bounded by the invocation deadline. Deterministic tests replace the wall clock with a virtual clock.

### `sn.crypto`

- `sn.crypto.sha256(text)` — lowercase hex SHA-256 digest.
- `sn.crypto.hmac_sha256(key, msg)` — lowercase hex HMAC-SHA256 digest. Rejects opaque `sn.secret.ref` handles.
- `sn.crypto.random_bytes(n)` — lowercase hex string for `1 <= n <= 1024` cryptographically random bytes.

### `sn.secret`

`sn.secret.ref(name)` returns an opaque, immutable Go userdata handle.
No plaintext secret ever enters Lua memory.

- `tostring(ref)` returns `<secret:redacted>`.
- Concatenation (`..`), indexing, mutation, `getmetatable()`, `sn.json.encode()`, flow return values, `sn.event.emit()`, `sn.kv.set()`, and `sn.fs.write()` all reject secret handles.
- Only host transports (`sn.http` and `sn.mail`) resolve a secret handle, and only after verifying that the target destination matches an operator-allowlisted HTTPS origin or SMTP host.

### `sn.http`

`sn.http` enforces a **default-deny egress policy**.
When no egress policy is configured, every HTTP request fails closed with `policy.denied`.

Functions: `sn.http.request(opts)`, `sn.http.get(url, opts)`, `sn.http.post(url, opts)`, `sn.http.put(url, opts)`, and `sn.http.delete(url, opts)`.

```lua
local res = sn.http.post("https://api.example.com/v1/items", {
  headers = { ["Content-Type"] = "application/json" },
  body = sn.json.encode({ sku = "A1" }),
  auth = sn.secret.ref("api_token"),
})
```

- Supported `auth` modes: `sn.secret.ref("name")` (bearer) or `{ ref = sn.secret.ref("name"), kind = "bearer" | "header" | "basic", header = "X-API-Key" }`.
- Plaintext strings in `auth` and raw `Authorization`/`Cookie`/`Host`/`X-Forwarded-*` caller headers fail closed with `policy.denied`.
- HTTP redirects are strictly disabled so credentials never forward to redirect targets.
- Responses that echo an injected credential fail closed with `policy.denied`.
- Completed HTTP exchanges (`2xx`, `3xx`, `4xx`, `5xx`) return `{ status = int, headers = table, body = string }`.
- Network, timeout, policy, and size failures raise structured errors (`http.timeout`, `http.network`, `policy.denied`, `secret.unavailable`, `http.response_too_large`).

### `sn.fs`

Workspace-confined filesystem operations: `sn.fs.read(path)`, `sn.fs.write(path, content)`, `sn.fs.append(path, content)`, `sn.fs.delete(path)`, and `sn.fs.list(path)`.

- Paths starting with `kit/` provide read-only access to non-protected kit assets.
- All other relative paths access the kit's private writable workspace.
- Path traversal (`..`), symlinks, FIFOs, `.sn-ignore` matches, dotfiles (`.sentinel/`, `.git/`, `.env`), credential files, and `fl/` or `lib/` executables fail closed.

### `sn.db`

Kit-scoped SQLite database (plus named PostgreSQL pools on Server via `sn.db.open(name)`):

- `sn.db.exec(sql, ...)` — executes a single statement with positional varargs and returns `{ ok = true, rows_affected = n, last_insert_id = id }`.
- `sn.db.query(sql, ...)` — returns an array table of row tables.
- `sn.db.one(sql, ...)` — returns the first row table or `nil`.
- `sn.db.transaction(fn)` — runs `fn()` inside one transaction and automatically rolls back on Lua error or context cancellation.
- `sn.db.schema()` — inspects table schema metadata.
- `sn.db.open(name)` — opens an operator-configured named database on NDX Sentinel Server (returns `capability.unavailable` on Companion).

Multi-statement SQL strings and connection-control statements (`ATTACH`, `VACUUM`, `COMMIT`) fail closed with `db.error`.
Constraint violations raise `db.constraint`; lock contention raises retryable `db.busy`.

### `sn.kv`

Kit-scoped SQLite key-value store backed by `_sn_kv`:

- `sn.kv.get(key)` — returns the decoded value or `nil` when absent or expired.
- `sn.kv.set(key, value, ttl_seconds)` — stores a JSON-bounded value with optional TTL.
- `sn.kv.delete(key)` — removes the key.
- `sn.kv.increment(key, delta)` — atomically adds `delta` (default `1`) and returns the new numeric value.

### `sn.event`

`sn.event.emit(topic, payload)` validates `kf.*` topic syntax and bounded JSON payload (rejecting secret handles) and dispatches matching event handlers.

### `sn.flow`

`sn.flow.call(target, input)` runs another flow synchronously inside a fresh `LState` in the same pinned catalog generation.
Pass either a short name in the same kit (`"child"`) or a canonical flow ID (`"acme-quotes:child"`).

### `sn.mail`

`sn.mail.send(opts)` delivers email over an operator-allowlisted `host:port` using mandatory STARTTLS whenever `auth = sn.secret.ref(...)` is supplied.

## Deterministic testing (`sre test`)

`sentinel sre test` and `snlite sre test` run two deterministic test formats through `internal/flowtest`:

1. **Declarative fixtures (`test/*.yaml`):** Set a fixed `clock`, stub `http` responses (with optional `expect_headers`), stub `secrets`, and ordered `steps` (`run` + `input` or `submit` + `data`) with `expect` checks (`result`, `error`, `events`, `db_query`).
2. **Lua unit tests (`test/*_test.lua`):** Execute each `test_*` function in an isolated `LState` with `require()` resolving actual `lib/*.lua` and `shared.*` libraries directly.

Every test case receives a fresh in-memory SQLite database, a read-only mount of the real kit directory, and a disposable writable workspace.
Real network sockets and real vault secrets remain blocked during tests.
