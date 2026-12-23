# sync.lua

Synchronizes the documentation SRE repository on a 5-minute cron schedule declared in `sn.git-sync/fl/sync.yaml`.

- Entrypoint: idiomatic `return function(ctx) ... end` (zero legacy `setup()`/`cleanup()` hooks).
- Lease: owner-fenced SQLite lease (`job_leases`) using `sn.db.exec` varargs; released on both success and failure via `pcall`.
- Auth: uses opaque `sn.secret.ref("prod_harness_token")` passed to `sn.http.get`/`sn.http.post` with allowlisted HTTPS origin.
- Reload: triggers `/hl/kt/<reload_kit>/rl` when `HEAD` advances.
