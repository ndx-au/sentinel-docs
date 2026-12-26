---
title: "Workflows and Patterns Guide"
description: "Workflow patterns for webhooks, schedules, events, forms, content, containers, errors, logs, and deterministic tests."
type: Guide
tags: [workflows]
status: stable
---

<!-- ndx-ste-mode: description -->

# Workflows and Patterns Guide

This guide gives production patterns for NDX Sentinel automation across both **NDX Sentinel Server** (`snprod`, `sndev`) and **NDX Sentinel Companion** (`snlite`, `snlitedev`).

Every example uses the unified M7 Lua runtime:

- Flows live under `fl/<name>.lua` and return one function: `return function(ctx) ... end`.
- `ctx` carries invocation data only (`ctx.id`, `ctx.flow`, `ctx.kit`, `ctx.input`, `ctx.trigger`, `ctx.meta`).
- Triggers (`cron`, `webhook`, `event`), limits, and required capabilities live in optional declarative `fl/<name>.yaml` sidecars so zero Lua runs during discovery or reload.
- All host capabilities live under `sn.*` (`sn.log.*`, `sn.http.*`, `sn.secret.ref(...)`, `sn.db.*`, `sn.kv.*`, `sn.fs.*`, `sn.json.encode`/`decode`, `sn.clock.*`, `sn.crypto.*`, `sn.event.emit`, `sn.flow.call`, `sn.mail.send`).
- Cron expressions use **5-field** syntax (`Minute Hour Dom Month Dow`) or `@every` descriptors.

---

## Webhook Patterns

External services such as Stripe, GitHub, and Shopify send HTTP POST requests to `/wh/<path>` (or kit-scoped `/kt/{ns}/{name}/wh/<path>`). Declare the webhook route in `fl/<name>.yaml` and handle the parsed payload from `ctx.input` in `fl/<name>.lua`.

### Pattern: Signed Webhook Handler

**When to use:** Whenever an external SaaS service delivers signed webhook events.

```yaml
# acme.billing/fl/stripe-webhook.yaml
name: stripe-webhook
triggers:
  - webhook: "/stripe"
requires:
  - db
```

```lua
-- acme.billing/fl/stripe-webhook.lua
return function(ctx)
  local input = ctx.input or {}
  sn.log.info("Stripe event received: " .. tostring(input.type))

  if input.type == "charge.succeeded" and input.data and input.data.object then
    local amount_dollars = input.data.object.amount / 100
    sn.log.info("Payment received: $" .. tostring(amount_dollars))
  end

  return { ok = true, event_type = input.type }
end
```

### Pattern: Idempotent Webhook Deduplication

**When to use:** External webhook senders retry deliveries for up to 72 hours. Deduplicate by event ID inside a `UNIQUE`-constrained SQLite table so repeated deliveries produce the same result without double-charging.

```yaml
# acme.billing/fl/stripe-dedup.yaml
name: stripe-dedup
triggers:
  - webhook: "/stripe-dedup"
requires:
  - db
```

```lua
-- acme.billing/fl/stripe-dedup.lua
return function(ctx)
  local event_id = ctx.input and ctx.input.id
  if not event_id then
    return { ok = false, error = "missing event id" }
  end

  local existing = sn.db.one(
    "SELECT event_id FROM processed_events WHERE event_id = ?",
    event_id
  )
  if existing then
    sn.log.info("Duplicate event skipped: " .. tostring(event_id))
    return { ok = true, duplicate = true }
  end

  sn.db.transaction(function()
    sn.db.exec(
      "INSERT INTO processed_events (event_id, processed_at) VALUES (?, ?)",
      event_id, sn.clock.now()
    )
    -- Apply business state changes in the same transaction
  end)

  return { ok = true, event_id = event_id }
end
```

---

## Cron Patterns

Declare 5-field cron schedules in `fl/<name>.yaml`. Cron jobs run while the harness is running and do not execute retroactively after downtime.

### Pattern: Daily Digest with Opaque Secret Auth

Plaintext secrets never enter Lua memory. Pass `sn.secret.ref("...")` directly to `sn.http` (or `sn.mail`) for an operator-allowlisted HTTPS origin:

```yaml
# acme.ops/fl/daily-digest.yaml
name: daily-digest
triggers:
  - cron: "0 9 * * *"
requires:
  - db
  - http
```

```lua
-- acme.ops/fl/daily-digest.lua
return function(ctx)
  sn.log.info("Generating daily digest...")

  local metrics = sn.db.query(
    "SELECT value FROM metrics WHERE created_at > datetime('now', '-1 day')"
  )
  if #metrics == 0 then
    sn.log.info("No metrics in the last 24 hours, skipping digest")
    return { ok = true, count = 0 }
  end

  local total = 0
  for _, m in ipairs(metrics) do
    total = total + m.value
  end
  local summary = { total = total, count = #metrics, avg = total / #metrics }

  local resp = sn.http.post("https://api.sendgrid.com/v3/mail/send", {
    auth = sn.secret.ref("sendgrid_api_key"),
    headers = { ["Content-Type"] = "application/json" },
    body = sn.json.encode({
      personalizations = {{ to = {{ email = "admin@example.com" }} }},
      from = { email = "noreply@example.com" },
      subject = "Daily Digest",
      content = {{ type = "text/plain", value = "Summary: " .. sn.json.encode(summary) }},
    }),
  })

  if resp.status ~= 202 then
    sn.log.error("Failed to send digest email, status: " .. tostring(resp.status))
  end

  return { ok = resp.status == 202, count = #metrics }
end
```

### Pattern: Health Check Ping

```yaml
# acme.ops/fl/health-ping.yaml
name: health-ping
triggers:
  - cron: "*/5 * * * *"
limits:
  timeout: 10s
requires:
  - http
  - event
```

```lua
-- acme.ops/fl/health-ping.lua
return function(ctx)
  local ok, resp = pcall(sn.http.get, "https://api.example.com/health", { timeout_ms = 5000 })
  if not ok then
    sn.log.error("Health check transport failed: " .. resp.code .. " (" .. tostring(resp.message) .. ")")
    sn.event.emit("kf.acme.ops.health_failed", { code = resp.code })
    return { ok = false, code = resp.code }
  end

  if resp.status == 200 then
    sn.log.info("Service healthy")
    return { ok = true, status = "healthy" }
  end

  sn.log.error("Service unhealthy, HTTP status: " .. tostring(resp.status))
  sn.event.emit("kf.acme.ops.health_failed", { status = resp.status })
  return { ok = false, status = "unhealthy", http_status = resp.status }
end
```

### Pattern: Periodic Cleanup

Delete expired rows on a weekly schedule. Note that `sn.db.exec` blocks connection-control statements (`VACUUM`, `ATTACH`, `COMMIT`) fail-closed; rely on SQLite page reuse or offline maintenance windows for file compaction.

```yaml
# acme.ops/fl/cleanup-logs.yaml
name: cleanup-logs
triggers:
  - cron: "0 3 * * 0"
requires:
  - db
```

```lua
-- acme.ops/fl/cleanup-logs.lua
return function(ctx)
  sn.log.info("Starting periodic cleanup...")

  local deleted = sn.db.exec(
    "DELETE FROM logs WHERE created_at < datetime('now', '-90 days')"
  )

  sn.log.info("Deleted " .. tostring(deleted.rows_affected) .. " log entries")
  return { ok = true, rows_deleted = deleted.rows_affected }
end
```

---

## Event and Multi-Kit Coordination Patterns

`sn.event.emit(topic, payload)` validates `kf.*` topic syntax and bounded JSON payloads (rejecting opaque `sn.secret.ref` handles) and dispatches matching event subscribers independently. For synchronous in-generation composition with isolated `LState` execution, use `sn.flow.call(target, input)`.

### Pattern: Event Cascade Across Kits

```lua
-- Kit: acme.billing / fl/payment-failed.lua
return function(ctx)
  local input = ctx.input or {}
  sn.db.exec("UPDATE invoices SET status = 'failed' WHERE payment_id = ?", input.id)

  sn.event.emit("kf.acme.billing.payment_failed", {
    customer_id = input.customer_id,
    amount = input.amount,
    invoice_id = input.invoice_id,
    failure_reason = input.failure_reason,
  })

  return { ok = true }
end
```

```yaml
# Kit: acme.notify / fl/on-payment-failed.yaml
name: on-payment-failed
triggers:
  - event: "kf.acme.billing.payment_failed"
requires:
  - http
```

```lua
-- Kit: acme.notify / fl/on-payment-failed.lua
return function(ctx)
  local payload = ctx.input or {}
  sn.http.post("https://hooks.example.com/billing-alerts", {
    auth = sn.secret.ref("alert_webhook_token"),
    headers = { ["Content-Type"] = "application/json" },
    body = sn.json.encode({
      text = "Payment failed for customer " .. tostring(payload.customer_id)
        .. ": " .. tostring(payload.failure_reason),
    }),
  })
  return { ok = true }
end
```

```yaml
# Kit: acme.analytics / fl/track-payment-failure.yaml
name: track-payment-failure
triggers:
  - event: "kf.acme.billing.payment_failed"
requires:
  - db
```

```lua
-- Kit: acme.analytics / fl/track-payment-failure.lua
return function(ctx)
  local payload = ctx.input or {}
  sn.db.exec(
    "INSERT INTO payment_metrics (event, reason, recorded_at) VALUES (?, ?, ?)",
    "failure", payload.failure_reason, sn.clock.now()
  )
  return { ok = true }
end
```

---

## Form Patterns

When a form in `fm/<name>.yaml` is submitted, NDX Sentinel emits `kf.{namespace}.{kit}.{form-stub}` and passes the submitted fields in `ctx.input`.

### Pattern: Multi-Step Form Workflow

```yaml
# acme.shop/fl/on-checkout.yaml
name: on-checkout
triggers:
  - event: "kf.acme.shop.checkout"
requires:
  - db
  - event
```

```lua
-- acme.shop/fl/on-checkout.lua
return function(ctx)
  local items = (ctx.input and ctx.input.items) or {}
  local email = ctx.input and ctx.input.email

  local total = 0
  for _, item_id in ipairs(items) do
    local item = sn.db.one("SELECT price FROM inventory WHERE id = ?", item_id)
    if not item then
      return { ok = false, error = "Item not found: " .. tostring(item_id) }
    end
    total = total + item.price
  end

  local cart_id = sn.crypto.random_bytes(16)
  sn.db.exec(
    "INSERT INTO carts (id, email, items, total, status) VALUES (?, ?, ?, ?, ?)",
    cart_id, email, sn.json.encode(items), total, "pending_payment"
  )

  sn.event.emit("kf.acme.shop.checkout_ready", {
    cart_id = cart_id,
    total = total,
    email = email,
  })

  return { ok = true, cart_id = cart_id, total = total }
end
```

```yaml
# acme.shop/fl/on-payment.yaml
name: on-payment
triggers:
  - event: "kf.acme.shop.payment"
requires:
  - db
  - http
  - event
```

```lua
-- acme.shop/fl/on-payment.lua
return function(ctx)
  local cart_id = ctx.input.cart_id
  local total = ctx.input.total

  local resp = sn.http.post("https://api.stripe.com/v1/charges", {
    auth = sn.secret.ref("stripe_api_key"),
    headers = { ["Content-Type"] = "application/json" },
    body = sn.json.encode({ amount = total, source = ctx.input.card_token }),
  })
  if resp.status ~= 200 then
    return { ok = false, error = "Payment failed", status = resp.status }
  end

  local charge = sn.json.decode(resp.body)
  sn.db.exec("UPDATE carts SET status = ? WHERE id = ?", "completed", cart_id)
  sn.event.emit("kf.acme.shop.order_completed", { cart_id = cart_id, charge_id = charge.id })

  return { ok = true, charge_id = charge.id }
end
```

---

## Content (`fcms`) and Compose Stack Patterns (Server)

On NDX Sentinel Server, `fcms` content writes use HTTP `PUT /fcms/{ns}/{name}/{slug}` and Compose stack lifecycle uses `/docker/{stub}/up` and `/docker/{stub}/down` (both authenticated via `sn.secret.ref("harness_token")` to an allowlisted loopback origin).

```lua
-- acme.ops/fl/start-dataplane.lua
return function(ctx)
  sn.log.info("Bringing dataplane stack up...")

  local resp = sn.http.post("http://127.0.0.1:8080/docker/dataplane/up", {
    auth = sn.secret.ref("harness_token"),
  })
  if resp.status ~= 200 then
    sn.log.error("Stack up failed: HTTP " .. tostring(resp.status))
    sn.event.emit("kf.acme.ops.pipeline_failed", { status = resp.status })
    return { ok = false, status = resp.status }
  end

  sn.log.info("Dataplane stack started")
  sn.event.emit("kf.acme.ops.pipeline_started", {})
  return { ok = true }
end
```

---

## Database Patterns

### Pattern: Multi-Step Atomic Transaction

`sn.db.transaction(fn)` automatically rolls back on any Lua error or context cancellation:

```lua
return function(ctx)
  local amount = ctx.input.amount
  local from_account = ctx.input.from_account
  local to_account = ctx.input.to_account

  sn.db.transaction(function()
    sn.db.exec("UPDATE accounts SET balance = balance - ? WHERE id = ?", amount, from_account)

    local account_a = sn.db.one("SELECT balance FROM accounts WHERE id = ?", from_account)
    if not account_a or account_a.balance < 0 then
      error("Insufficient funds")
    end

    sn.db.exec("UPDATE accounts SET balance = balance + ? WHERE id = ?", amount, to_account)
    sn.db.exec(
      "INSERT INTO transactions (from_id, to_id, amount, created_at) VALUES (?, ?, ?, ?)",
      from_account, to_account, amount, sn.clock.now()
    )
  end)

  sn.log.info("Transfer complete")
  return { ok = true }
end
```

### Pattern: Cursor-Based Pagination

```lua
return function(ctx)
  local page_size = 50
  local cursor = (ctx.input and ctx.input.cursor) or "0"

  local rows = sn.db.query(
    "SELECT * FROM orders WHERE id > ? ORDER BY id LIMIT ?",
    cursor, page_size + 1
  )

  local has_more = #rows > page_size
  if has_more then
    table.remove(rows)
  end

  local next_cursor = nil
  if has_more and #rows > 0 then
    next_cursor = rows[#rows].id
  end

  return { orders = rows, next_cursor = next_cursor, has_more = has_more }
end
```

### Pattern: Batch Processing in Transactions

```lua
return function(ctx)
  local items = (ctx.input and ctx.input.items) or {}
  local batch_size = 100

  for i = 1, #items, batch_size do
    local stop = math.min(i + batch_size - 1, #items)
    sn.db.transaction(function()
      for j = i, stop do
        sn.db.exec(
          "INSERT INTO processed (id, data) VALUES (?, ?)",
          items[j].id, sn.json.encode(items[j])
        )
      end
    end)
    sn.log.info("Processed " .. tostring(stop) .. " of " .. tostring(#items) .. " items")
  end

  return { ok = true, total = #items }
end
```

---

## Error Handling and State Patterns

### Pattern: Graceful Degradation with `sn.kv` Cache

```lua
return function(ctx)
  local ok, resp = pcall(sn.http.get, "https://api.example.com/data", { timeout_ms = 5000 })
  if ok and resp.status == 200 then
    local data = sn.json.decode(resp.body)
    sn.kv.set("latest_data", data, 3600)
    return data
  end

  sn.log.warn("API unavailable, falling back to cached data")
  local cached = sn.kv.get("latest_data")
  if cached then
    return cached
  end
  return { status = "unavailable", note = "No cached data available" }
end
```

### Pattern: Exponential Backoff Retry with Structured Errors

Inspect `err.retryable` on capability errors and sleep with context-cancellable `sn.clock.sleep(ms)` (which advances virtually in deterministic tests):

```lua
local function retry_with_backoff(fn, max_attempts)
  for attempt = 1, max_attempts do
    local ok, result = pcall(fn)
    if ok then
      return result
    end
    local retryable = type(result) == "userdata" and result.retryable
    if attempt < max_attempts and retryable then
      local delay_ms = (2 ^ (attempt - 1)) * 1000
      sn.log.warn("Attempt " .. tostring(attempt) .. " failed (" .. tostring(result) .. "); retrying")
      sn.clock.sleep(delay_ms)
    else
      sn.log.error("Operation failed: " .. tostring(result))
      error(result)
    end
  end
end

return function(ctx)
  local data = retry_with_backoff(function()
    local resp = sn.http.post("https://api.example.com/submit", {
      auth = sn.secret.ref("api_token"),
      headers = { ["Content-Type"] = "application/json" },
      body = sn.json.encode(ctx.input),
    })
    if resp.status >= 500 then
      error("HTTP " .. tostring(resp.status))
    end
    return sn.json.decode(resp.body)
  end, 3)

  return { ok = true, result = data }
end
```

### Pattern: Structured Logging with Execution Correlation

Always include `ctx.id` and business identifiers in log lines so operators can trace runs via `/ex/{id}/lg` or `/v2/executions/{id}/logs`:

```lua
return function(ctx)
  local order_id = ctx.input.order_id
  sn.log.info("Processing order " .. tostring(order_id) .. " (exec=" .. ctx.id .. ")")

  local ok, result = pcall(sn.flow.call, "charge-order", { order_id = order_id })
  if not ok then
    sn.log.error("Order failed: " .. tostring(result) .. " (exec=" .. ctx.id .. ", order=" .. tostring(order_id) .. ")")
    return { ok = false, error = tostring(result) }
  end

  return { ok = true, result = result }
end
```

---

## Deterministic Testing Patterns (`sre test`)

Both `sentinel sre test` and `snlite sre test` execute deterministic test suites through `internal/flowtest` with zero live sockets and zero real vault secrets.

### Pattern: Declarative Multi-Step Fixture (`test/charge.yaml`)

```yaml
name: charge-happy-path
clock: "2026-12-24T00:00:00Z"
secrets:
  stripe_api_key: "stub-token"
http:
  - method: POST
    url: "https://api.stripe.com/v1/charges"
    status: 200
    body: '{"id":"ch_123","status":"succeeded"}'
steps:
  - run: acme.billing/on-payment
    input:
      cart_id: "cart_1"
      total: 2000
      card_token: "tok_test"
    expect:
      result:
        ok: true
        charge_id: "ch_123"
```

### Pattern: Lua Unit Test (`test/invoice_test.lua`)

Each `test_*` function executes in a fresh isolated `LState` with a disposable in-memory SQLite database and `require()` bound to the kit's real `lib/*.lua` and `shared/*.lua` modules:

```lua
function test_invoice_create_and_fetch()
  local invoice = require("invoice")
  sn.db.exec("CREATE TABLE invoices (id TEXT PRIMARY KEY, amount REAL, customer_id TEXT, status TEXT, created_at TEXT)")

  local id = invoice.create(4200, "cust_1")
  local row = invoice.get(id)
  assert(row ~= nil, "expected invoice row")
  assert(row.amount == 4200, "expected amount 4200")
end
```

Run all kit tests with:

```bash
sentinel sre test -p .
# or with Companion:
snlite sre test -p .
```
