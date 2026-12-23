-- sn.git-sync/fl/sync.lua
-- Runs a git sync on the SRE every 5 minutes when enabled via ctx.input or
-- operator configuration, using M7 sn.* capabilities and opaque secret refs.

local JOB_KEY = "sn.git-sync:sync"

local function decode_json_safe(body)
  if not body or body == "" then
    return nil
  end
  local ok, decoded = pcall(sn.json.decode, body)
  if not ok then
    return nil
  end
  return decoded
end

local function release_lease(exec_id)
  pcall(
    sn.db.exec,
    "DELETE FROM job_leases WHERE job_key = ? AND owner_exec_id = ?",
    JOB_KEY,
    exec_id
  )
end

return function(ctx)
  local cfg = ctx.input or {}
  if cfg.enabled == false then
    sn.log.debug("Skipping git sync: disabled by input")
    return { skipped = true, reason = "disabled" }
  end

  -- Owner-fenced flow-level lease so slow syncs never overlap across ticks.
  sn.db.exec([[
    CREATE TABLE IF NOT EXISTS job_leases (
      job_key TEXT PRIMARY KEY,
      owner_exec_id TEXT NOT NULL,
      lease_until TEXT NOT NULL
    )
  ]])
  local ins = sn.db.exec(
    "INSERT OR IGNORE INTO job_leases (job_key, owner_exec_id, lease_until) VALUES (?, ?, datetime('now', '+4 minutes'))",
    JOB_KEY,
    ctx.id
  )
  local acquired = (ins.rows_affected == 1)
  if not acquired then
    local take = sn.db.exec(
      "UPDATE job_leases SET owner_exec_id = ?, lease_until = datetime('now', '+4 minutes') WHERE job_key = ? AND lease_until < datetime('now')",
      ctx.id,
      JOB_KEY
    )
    acquired = (take.rows_affected == 1)
  end
  if not acquired then
    sn.log.warn("Skipping git sync: previous sync lease still active")
    return { skipped = true, reason = "lease_active" }
  end

  local ok, res = pcall(function()
    local base_url = (cfg.harness_url or "https://127.0.0.1:8290"):gsub("/+$", "")
    local sync_path = cfg.mode == "pull" and "/git/pull" or "/git/sync"
    local reload_kit = cfg.reload_kit or "sn/docs"
    local auth = sn.secret.ref("prod_harness_token")
    local headers = {
      ["Accept"] = "application/json",
      ["Content-Type"] = "application/json",
    }

    local before_head = ""
    local info_ok, info_resp = pcall(sn.http.get, base_url .. "/git/info", {
      headers = headers,
      auth = auth,
    })
    if info_ok and info_resp and info_resp.status == 200 then
      local info_data = decode_json_safe(info_resp.body)
      if type(info_data) == "table" and info_data.head then
        before_head = tostring(info_data.head)
      end
    end

    local sync_resp = sn.http.post(base_url .. sync_path, {
      headers = headers,
      body = "{}",
      auth = auth,
    })
    if sync_resp.status ~= 200 then
      error("git sync HTTP status: " .. tostring(sync_resp.status))
    end
    local sync_data = decode_json_safe(sync_resp.body)
    if type(sync_data) == "table" and sync_data.ok == false then
      error("git sync error: " .. tostring(sync_data.err or sync_data.msg or "unknown"))
    end

    local after_head = before_head
    local post_ok, post_resp = pcall(sn.http.get, base_url .. "/git/info", {
      headers = headers,
      auth = auth,
    })
    if post_ok and post_resp and post_resp.status == 200 then
      local post_data = decode_json_safe(post_resp.body)
      if type(post_data) == "table" and post_data.head then
        after_head = tostring(post_data.head)
      end
    end

    local head_changed = (before_head ~= "" and after_head ~= "" and before_head ~= after_head)
    local reloaded = false
    if head_changed and string.lower(reload_kit) ~= "none" then
      local rl_ok, rl_resp = pcall(sn.http.post, base_url .. "/hl/kt/" .. reload_kit .. "/rl", {
        headers = headers,
        body = "{}",
        auth = auth,
      })
      if rl_ok and rl_resp and rl_resp.status == 200 then
        local rl_data = decode_json_safe(rl_resp.body)
        reloaded = not (type(rl_data) == "table" and rl_data.ok == false)
      end
    end

    sn.log.info("Production git sync complete")
    return {
      synced = true,
      mode = sync_path,
      before_head = before_head,
      after_head = after_head,
      head_changed = head_changed,
      reloaded = reloaded,
    }
  end)

  release_lease(ctx.id)
  if not ok then
    sn.log.error("Production git sync failed: " .. tostring(res))
    error(res)
  end
  return res
end
