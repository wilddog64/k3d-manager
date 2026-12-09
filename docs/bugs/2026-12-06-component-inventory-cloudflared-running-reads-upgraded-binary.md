# `component-inventory` reports the upgraded cloudflared on disk as "running" while the tunnel still runs the old binary

**Status:** LIVE-VERIFIED — fix ddbdc5e1, E2 on m5 2026-12-06 (deploy/hub accad8b0)
**Live evidence:** 2026-12-06 · run component-inventory-1796560919 · env m5-hub · scenario cloudflared-running-older-than-installed · commit ddbdc5e1 · proves E2
**Fix commit:** ddbdc5e1
**Priority:** P2 (proposed; Neon classifies) — the drift report shows no drift exactly when a restart is owed (the case it exists for); workaround: Cloudflare dashboard or `lsof -p <pid>`
**Introduced by:** 68cf7c19 (v1.49.0 plan 5 child A); the method is in the spec table (`ps -o comm=`)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Prior art:** none above threshold — identifier pass (`component_inventory`, `cloudflared` + `--version`) found only `docs/bugs/2026-11-23-root-installers-source-writable-checkout.md`, read, unrelated (git `--version`)

## What happened

m5 hub, `10b4f207`, 2026-12-06 ~02:57Z, read-only:

- Cloudflare dashboard (operator screenshot): tunnel Healthy, 1 replica, version **2026.10.7**.
- Inventory `collect()` for cloudflared: installed `2026.11.1` (brew), running `2026.11.1` (method `process`) → no drift.
- Tunnel pid 18779 started `Wed Nov 11 06:16:03 2026`; `ps -o comm= -p 18779` → `/opt/homebrew/bin/cloudflared`, a
  symlink now pointing to `../Cellar/cloudflared/2026.11.1/bin/cloudflared` (built 2026-11-17).
- `lsof -p 18779` → `/opt/homebrew/Cellar/cloudflared/2026.10.7/bin/cloudflared`; that Cellar directory no longer
  exists (only `2026.11.1`), i.e. the running binary was upgraded and cleaned up underneath the process.

## Cause (read from code)

`scripts/lib/component_inventory/collect.py:88-93` takes the path from `ps -o comm=` and runs `<path> --version`.
After `brew upgrade`, that path resolves to the new binary, so "running" reports the installed version, never the
executing one. The spec table (`docs/plans/v1.49.0-component-inventory-a-hub-version-drift.md:35`) prescribes this
method while intending "the binary the PID runs".

## Fix options (for triage)

1. Read the executable the process actually mapped (`lsof -p <pid> -Fn`, the `txt` entry), parse the version from its
   Cellar path, or run it when it still exists; report `unavailable` rather than the symlink's target otherwise.
2. Or ask the running process: the tunnel's metrics endpoint (`/ready` already used by host-status) or
   `build_info` metric, if it carries the version (prove on 2026.10.7 before choosing).

Operational note (not this bug): the tunnel is on 2026.10.7 until it is restarted; restart is the operator's call.
