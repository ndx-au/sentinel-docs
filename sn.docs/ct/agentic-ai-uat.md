---
title: "Agentic AI — UAT trail"
description: "Built-in AI is on hold. This page records an earlier acceptance trail."
type: Playbook
tags: [ai, uat]
status: draft
---

<!-- ndx-ste-mode: description -->

# Agentic AI — UAT trail

Built-in AI is on hold.
Sentinel will not release `sn.ai`, `sn.memory`, or `sn.rag`.
The functions remain in this repository.
Do not use them for new flows.

Do not run this trail for a new project.
The steps below record an earlier acceptance path.
Sample payloads remain in the sections.

Primary commands in the record are POSIX (`sentinel` or the local `sndev` build).
Paths in the record use `$SRE`.
PowerShell is an optional Windows appendix.

| Reference | Path |
|-----------|------|
| Architecture spec (harness repo) | [`specs/agentic-ai.md`](https://github.com/ndx-au/sentinel/blob/main/specs/agentic-ai.md) |
| Operator guide | [Agentic AI operator guide](/agentic-ai-operator) |
| Provider extension | [AI provider extension](/ai-provider-extension) |
| UAT SRE (no git) | `$SRE` (example: `/home/$USER/sre/agentic-uat`) |

The earlier trail takes about 60 to 90 minutes with a live API key.
Sections marked *(no key)* do not need a key.

---

## 0 — UAT sandbox

The trail uses a dedicated SRE outside the harness repo:

```
$SRE=/home/$USER/sre/agentic-uat
```

### 0.1 Create (if missing)

```bash
SRE=/home/$USER/sre/agentic-uat   # or any dedicated directory
HARNESS=/path/to/sentinel         # harness checkout; optional if sentinel is on PATH
SRE_INIT=/path/to/sre-init        # https://github.com/ndx-au/sre-init

mkdir -p "$SRE"
cd "$SRE"

sentinel sre init --minimal \
  --with-local "$SRE_INIT" \
  --with-bundle core \
  --with-bundle examples
```

Use `./sndev` from the harness checkout if you are running a local dev binary instead of `sentinel`.

### 0.2 Vault passphrase (required for secrets)

Edit `$SRE/.sentinel/config.json` and set:

```json
"vault_passphrase": "uat-trail-2026!"
```

The harness creates the vault database at first start. You can also export:

```bash
export SENTINEL_VAULT_PASSPHRASE="uat-trail-2026!"
```

### 0.3 Environment shortcuts

Create `.env` in the UAT root (gitignored by default `.gitignore`):

```dotenv
HARNESS_URL=http://127.0.0.1:8080
SENTINEL_VAULT_PASSPHRASE=uat-trail-2026!
# After first start, paste token from .sentinel/config.json → api.tokens[0].token
SENTINEL_API_KEY=
```

### 0.4 Verify kits

```bash
sentinel -p "$SRE" sre test sn.core-agent/md -f agent -v
sentinel -p "$SRE" sre test sn.core-agent/fl -f assistant -v
```

| Check | Pass |
|-------|------|
| `sn.core-agent` present with `md/agent.lua` | ☐ |
| Kit tests pass | ☐ |

---

## 1 — Start harness and dashboard

The **dashboard starts standalone** (healthy without a harness). Attach the UAT harness from **Instances** when ready, or start the harness first and connect manually.

There is no root `start` command.

```bash
SRE=/home/$USER/sre/agentic-uat

# Terminal A — dashboard (no harness required; -d auto-clears stale PID/port)
sentinel dashboard start -p "$SRE" -d

# Terminal B — harness API (when you are ready for flow/API tests)
sentinel harness start -p "$SRE" -d
```

Dashboard binds **http://127.0.0.1:9090**. Dashboard logs live under `$HOME/.sentinel/` (for example `$HOME/.sentinel/dashboard-9090.log`). Harness daemon logs live under `$SRE/.sentinel/` (for example `$SRE/.sentinel/harness-8080.log`).

**Attach harness in dashboard:** open **http://127.0.0.1:9090/instances** → connect to `127.0.0.1:8080` (SRE path `$SRE`).

Optional: `sentinel dashboard start localhost:8080 -p "$SRE" -d` tries attachment after listen but still starts if the harness is down.

Open **http://127.0.0.1:9090** (dashboard) or **http://127.0.0.1:8080** (API direct, after harness is up).

### Dashboard troubleshooting

| Symptom | Fix |
|---------|-----|
| `not yet healthy` on `-d` start | Rebuild recent `sentinel` / `sndev`. Check `$HOME/.sentinel/dashboard-9090.log`. |
| `PID file exists` (foreground) | Confirm delete, or use `-d` to auto-replace. |
| Attach 502 on Instances | Start harness (Terminal B) first, then connect. |
| Port 9090 in use (foreground) | Confirm kill, or use `-d` to auto-replace. |

Copy the API bearer token from `$SRE/.sentinel/config.json`:

```bash
python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["api"]["tokens"][0]["token"])' "$SRE/.sentinel/config.json"
```

Set `$TOKEN` for curl examples:

```bash
TOKEN="<paste-token>"
BASE="http://127.0.0.1:8080"
```

| Check | Pass |
|-------|------|
| Harness starts without errors | ☐ |
| Dashboard loads `/agents` | ☐ |
| Token works: `curl -s -H "Authorization: Bearer $TOKEN" $BASE/hl` | ☐ |

---

## 2 — Vault secret

**Sample secret name:** `openai_api_key_uat`  
**Sample value:** your real `sk-...` key (or a mock key if you only test validation failure paths).

### CLI

```bash
export SENTINEL_VAULT_PASSPHRASE="uat-trail-2026!"
sentinel -p "$SRE" secret set openai_api_key_uat
# paste key at prompt
```

### HTTP

```bash
curl -s -X POST "$BASE/sc" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"name":"openai_api_key_uat","value":"sk-YOUR-KEY-HERE"}'
```

| Check | Pass |
|-------|------|
| Secret listed on Secrets page or `GET /sc` | ☐ |

---

## 3 — Register AI vendors (API Library)

### 3.1 OpenAI — primary smoke vendor

**Vendor ID:** `openai-uat`

```bash
curl -s -X POST "$BASE/lib" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "id": "openai-uat",
    "display_name": "OpenAI UAT",
    "auth_type": "bearer",
    "meta": {
      "capabilities": { "ai": true, "chat": true },
      "auth": { "secret_ref": "openai_api_key_uat" },
      "runtime": {
        "provider": "openai",
        "default_model": "gpt-4o-mini",
        "allowed_models": ["gpt-4o-mini", "gpt-4o"]
      }
    }
  }'
```

**Dashboard:** API Library → New vendor → paste the same `meta` fields.

### 3.2 Ollama — unsupported adapter demo *(no key)*

**Vendor ID:** `ollama-uat` — exercises `unsupported_adapter` / dashboard `adapter_status`.

First store a dummy secret:

```bash
curl -s -X POST "$BASE/sc" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"name":"ollama_key_uat","value":"local-not-used"}'
```

Register vendor:

```bash
curl -s -X POST "$BASE/lib" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "id": "ollama-uat",
    "display_name": "Ollama UAT (deferred)",
    "auth_type": "bearer",
    "meta": {
      "capabilities": { "ai": true, "chat": true },
      "auth": { "secret_ref": "ollama_key_uat" },
      "runtime": {
        "provider": "ollama",
        "default_model": "llama3"
      }
    }
  }'
```

Restart harness after library changes if providers do not appear:

```bash
# stop the Terminal B process, then:
sentinel harness start -p "$SRE" -d
```

| Check | Pass |
|-------|------|
| `openai-uat` in API Library | ☐ |
| `ollama-uat` in API Library | ☐ |

---

## 4 — Validate providers (Agents → Providers)

### OpenAI

```bash
curl -s -X POST "$BASE/lib/openai-uat/validate" \
  -H "Authorization: Bearer $TOKEN"
```

**Expect:** `status: valid` (with a real key and egress). Audit event written.

### Ollama *(no key)*

```bash
curl -s -X POST "$BASE/lib/ollama-uat/validate" \
  -H "Authorization: Bearer $TOKEN"
```

**Expect:** `unsupported_adapter` (not `unchecked`).

### Dashboard

Agents → **Providers** tab:

| Vendor | Adapter badge | Pass |
|--------|---------------|------|
| OpenAI UAT | `active` | ☐ |
| Ollama UAT | `unsupported` + hint linking [AI provider extension](/ai-provider-extension) | ☐ |

---

## 5 — Release controls

Enable AI for full smoke. **Sample release payload:**

```bash
curl -s -X PUT "$BASE/ai/release" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "ai_enabled": true,
    "memory_enabled": true,
    "rag_enabled": false,
    "canary_percent": 100,
    "rollback_active": false
  }'
```

**Dashboard:** Agents → **Release** — match the same values.

| Check | Pass |
|-------|------|
| `GET /ai/release` shows `ai_enabled: true`, `canary_percent: 100` | ☐ |
| Rollback off | ☐ |

---

## 6 — Core agent flow (`sn-core-agent:assistant`)

**Sample params:**

```json
{
  "agent_id": "uat-bot",
  "session_id": "trail-session-1",
  "message": "Summarize what Sentinel agentic AI provides in two sentences.",
  "model": "gpt-4o-mini",
  "persona": {
    "name": "UAT Assistant",
    "mission": "Verify harness AI path end-to-end.",
    "goals": ["Be concise", "Confirm sn.ai.chat works"]
  }
}
```

AI tool, filesystem, and native HTTP effects can block until `.sentinel/execution-policy.json` grants the operation and, when the grant requires approval, `sentinel approvals grant` issues a matching ticket.

### HTTP

```bash
curl -s -X POST "$BASE/fl/sn-core-agent:assistant/run" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "agent_id": "uat-bot",
    "session_id": "trail-session-1",
    "message": "Summarize what Sentinel agentic AI provides in two sentences.",
    "model": "gpt-4o-mini"
  }'
```

### CLI

```bash
sentinel -p "$SRE" run sn-core-agent:assistant \
  --params-json '{"agent_id":"uat-bot","session_id":"trail-session-1","message":"Hello from UAT trail","model":"gpt-4o-mini"}'
```

**Expect:** `ok: true`, body includes `reply` with model text (not `"sn.ai is disabled"`).

| Check | Pass |
|-------|------|
| Flow succeeds | ☐ |
| `reply` is non-empty | ☐ |

---

## 7 — Memory continuity (second turn)

Same `agent_id` + `session_id`, new message:

```bash
curl -s -X POST "$BASE/fl/sn-core-agent:assistant/run" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "agent_id": "uat-bot",
    "session_id": "trail-session-1",
    "message": "What was my first question in this session?",
    "model": "gpt-4o-mini"
  }'
```

**Expect:** Model references prior turn (memory hydrated through `sn.md.agent.run` → `agent_memory`).

**Dashboard:** Agents → **Memory** — session `trail-session-1` shows turns.

| Check | Pass |
|-------|------|
| Second turn acknowledges prior context | ☐ |
| Memory inventory lists session | ☐ |

---

## 8 — Examples flow (`sn-eg-support:handle_ticket`)

```bash
curl -s -X POST "$BASE/fl/sn-eg-support:handle_ticket/run" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"text":"I cannot log in after the upgrade. This is urgent."}'
```

**Sample expected shape:**

```json
{
  "ok": true,
  "priority": "high",
  "escalate": true,
  "reply": "<model-generated support reply>"
}
```

| Check | Pass |
|-------|------|
| Flow returns `reply` | ☐ |
| `priority` / `escalate` populated | ☐ |

---

## 9 — Canary partial rollout *(no key for math-only check)*

Set canary to **0**. Make sure that all executions report AI disabled:

```bash
curl -s -X PUT "$BASE/ai/release" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"ai_enabled":true,"memory_enabled":true,"rag_enabled":false,"canary_percent":0,"rollback_active":false}'
```

Run assistant again:

```bash
curl -s -X POST "$BASE/fl/sn-core-agent:assistant/run" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"message":"This should fail canary","agent_id":"uat-bot","session_id":"canary-test"}'
```

**Expect:** Error / `sn.ai is disabled` in flow result.

Restore full rollout:

```bash
curl -s -X PUT "$BASE/ai/release" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"ai_enabled":true,"memory_enabled":true,"rag_enabled":false,"canary_percent":100,"rollback_active":false}'
```

| Check | Pass |
|-------|------|
| `canary_percent: 0` blocks chat | ☐ |
| `canary_percent: 100` restores chat | ☐ |

---

## 10 — Emergency rollback

```bash
curl -s -X PUT "$BASE/ai/release" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"ai_enabled":true,"memory_enabled":true,"rag_enabled":true,"canary_percent":100,"rollback_active":true}'
```

Run assistant — **expect** disabled.

Clear rollback when done:

```bash
curl -s -X PUT "$BASE/ai/release" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"rollback_active":false,"canary_percent":100}'
```

| Check | Pass |
|-------|------|
| Rollback disables `sn.ai` immediately | ☐ |
| Clearing rollback re-enables | ☐ |

---

## 11 — Observability

### Traces

```bash
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/ai/traces?limit=5"
```

**Dashboard:** Agents → **Traces** — successful `chat` rows for sections 6–8.

### Metrics

```bash
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/ai/metrics?window_hours=24"
```

### Audit (validation events)

```bash
curl -s -H "Authorization: Bearer $TOKEN" "$BASE/ai/audit?limit=10"
```

| Check | Pass |
|-------|------|
| Trace for successful assistant run | ☐ |
| Metrics show activity | ☐ |
| Audit includes provider validation | ☐ |

---

## 12 — Scaffold preset *(optional)*

Generate a new agent flow from harness scaffold:

```bash
cd "$SRE"
sentinel -p "$SRE" sre flow new my-uat-agent --kit sn.core-agent --preset agent -n
```

Open `sn.core-agent/fl/my-uat-agent.lua` — **expect** `sn.md.agent.run({...})`, not inlined persona/memory/chat.

| Check | Pass |
|-------|------|
| Generated flow delegates to `sn.md.agent.run` | ☐ |

---

## 13 — RAG *(optional — requires PG)*

Skip unless PostgreSQL + pgvector are configured in `sentinel.yaml` and RAG subsystem is initialized.

1. Enable `rag_enabled: true` on Release.
2. Ingest sample docs through `sn.core-rag` or dashboard RAG page.
3. Run assistant with RAG params:

```json
{
  "agent_id": "uat-bot",
  "session_id": "rag-trail",
  "message": "What does the runbook say about restart?",
  "rag": { "query": "service restart procedure", "limit": 3 }
}
```

**Expect:** `rag_hits` array in result when hits exist.

| Check | Pass |
|-------|------|
| RAG context prepended (optional) | ☐ |

---

## 14 — Harness regression *(no SRE required)*

From the harness repo:

```bash
cd /path/to/sentinel
go test ./internal/api -count=1 -run TestAgenticAIOperatorPath
go test ./internal/ai -count=1 -run "BuildClient|Adapter"
go test ./internal/rag -count=1 -run TestRetrievalEvalRegression
go test ./internal/scaffold -count=1 -run Preset
```

| Check | Pass |
|-------|------|
| All commands exit 0 | ☐ |

---

## Final sign-off

| Area | Pass |
|------|------|
| Vault + API Library + validate | ☐ |
| Release + canary + rollback | ☐ |
| `sn-core-agent:assistant` + memory | ☐ |
| `sn-eg-support:handle_ticket` | ☐ |
| Traces / metrics / audit | ☐ |
| Unsupported adapter (`ollama-uat`) | ☐ |
| Scaffold preset (optional) | ☐ |

**Tester:** _______________ **Date:** _______________ **Harness build:** _______________

**Notes:**

---

## Appendix — Windows (optional)

PowerShell is optional. Do not treat a drive letter as required. Use a generic `$SRE` (for example `$HOME\sre\agentic-uat`). The binary is `sentinel.exe` or a local `sndev.exe` from the harness checkout. There is no root `start` command.

```powershell
$SRE = "$HOME\sre\agentic-uat"
$HARNESS = "<path-to-sentinel-checkout>"

New-Item -ItemType Directory -Force -Path $SRE | Out-Null
Set-Location $SRE

& "$HARNESS\sentinel.exe" sre init --minimal --with-bundle core --with-bundle examples

& "$HARNESS\sentinel.exe" dashboard start -p $SRE -d
& "$HARNESS\sentinel.exe" harness start -p $SRE -d
```

Dashboard: **http://127.0.0.1:9090**. Logs: `$HOME\.sentinel\`. Then follow the POSIX HTTP steps above.

---

## Related docs

- [Agentic AI operator guide](/agentic-ai-operator).
- [RAG retrieval evaluation](/rag-evaluation).
- [AI provider extension](/ai-provider-extension).
- [Agentic AI spec](https://github.com/ndx-au/sentinel/blob/main/specs/agentic-ai.md).
