# `make host-status` reports a healthy hub webhook as `down`: its 2 s probe timeout is below the webhook's own 8 s per-backend smoke timeout

**Status:** LIVE-VERIFIED — fix 724f2688, E2 on m5 2026-12-06 (3/3 healthy, deploy/hub accad8b0)
**Live evidence:** 2026-12-06 · run host-status-1796561726 · env m5-hub · scenario host-status-three-runs-webhook-healthy · commit 724f2688 · proves E2
**Fix commit:** 724f2688
**Priority:** P2 (proposed; Neon classifies) — the hub status view shows a false `down` webhook and a false `origin_down` tunnel and exits 1; workaround: `make webhook-doctor` (15 s) or a rerun
**Introduced by:** 243e4022 (v1.49.0 plan 4 child A, `v149-hostctl-a`)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
**Prior art:** docs/bugs/2026-10-27-webhook-doctor-aggregate-timeout-recommends-restart.md (0.834) — read, same class in a different client (fixed `eafe42da`: 15 s budget, timeout is not an outage); also docs/issues/2026-09-16-status-webhook-health-timeout.md (0.819), docs/issues/2026-08-18-status-webhook-health-timeout.md (0.812), docs/bugs/archive/2026-08-20-pre-v1.26/2026-06-06-acg-status-health-check-timeout-too-short.md (0.807): the 5th client of this route to ship a timeout below its sweep time

## What happened

Live E3 of `docs/plans/v1.49.0-host-control-plane-a-read-only-status.md`, m5 hub, deploy/hub `10b4f207`
(`hub-promote/20261206T023712Z`), 2026-12-06 02:43–02:50Z, operator pane with the login Keychain unlocked:

- `make host-status` → `webhook down 5774 … probe failed`, `cloudflare-tunnel origin_down 18779 … 200 4`, exit 1.
  (A first run before the Keychain unlock gave `webhook unknown … no_credential`, exit 2, as specified.)
- Same minute, same endpoint and reader token: `curl … /api/v1/health?quick=1` → `HTTP 200 in 0.877s`,
  `all_ok=True`, 6 services all `ok`. Cloudflare dashboard: tunnel Healthy, 1 replica, cloudflared 2026.10.7.
- A step-by-step replay of the probe (`HEARTBEAT._reader_token`, `HEARTBEAT._NoRedirect` opener, 2 s timeout; only
  `NO_PROXY` set, urllib proxies `['no']`): `open: EXC TimeoutError after 2.01s`.
- Latency of the same call with a 15 s timeout, Python urllib: 6.58 s, 0.84 s, 0.92 s, 1.21 s; curl: 0.92, 0.84,
  0.91, 0.79 s. Launchd pids of webhook, cloud-bridge and tunnel were unchanged across all runs (nothing restarted).

## Cause (read from code)

- `scripts/lib/host_status/probes.py:138` calls `HEARTBEAT._webhook({...}, 2)`: a 2 s client timeout; a timeout is
  reported as not responsive → `probe_status` `failed` → webhook `down` (`classify.py:15-22`), and a `down` webhook
  makes the tunnel `origin_down` (`classify.py:27-28`).
- The endpoint is not cached: each `?quick=1` request runs live HTTP probes of 6 backends, each with `timeout=8`
  (`scripts/lib/webhook/smoke.py:612`), some over public Cloudflare hostnames (Grafana). Its latency is the slowest
  backend, normally ~0.8 s with spikes (6.58 s observed). Other clients of the same route use 15 s
  (`bin/k3dm-webhook-doctor`) and 5 s (`bin/k3dm-heartbeat` default `timeout_seconds`).
- Offline tests use an `opener` stub / instant stub server, so no test could see the real latency.

## Fix options (for triage)

1. Raise the host-status webhook probe timeout above the server's own per-backend bound (e.g. 10 s, > 8 s plus
   overhead), keeping `no_credential` → `unknown`.
2. Report a timeout distinctly (`probe_status` `timeout` → webhook `unknown`, not `down`), so a slow-but-alive webhook
   never reads as down; combine with 1.
3. Pattern (5th client with this bug): one shared client timeout for `/api/v1/health?quick=1`, derived from the
   server's per-backend bound, so a new client cannot pick its own (candidate ideas row at triage).
4. Separate idea, not this bug: give the heartbeat probe a cause code (timeout / HTTP code / shape) instead of
   `(False, None)`; it cost three diagnostic rounds on 12-06.
