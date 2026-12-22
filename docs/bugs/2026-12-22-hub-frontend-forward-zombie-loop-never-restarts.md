# Public frontend 502 for 28 hours: the hub's Hostinger frontend forward went zombie and its loop never restarts it

**Status:** OPEN — captured; service restored 2026-12-22 11:55 UTC (Claude, operator "go ahead to fix P1 bug")
**Priority:** P1 (proposed; public frontend down with no visitor workaround; restored by hand, cause not fixed)
**Introduced by:** unknown
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** spec — since 2026-12-22
**Prior art:** docs/bugs/2026-10-20-hostinger-multi-service-502-kubernetes-api-timeouts.md (exact grep) — read, different
cause (M4→Hostinger path outage); docs/bugs/2026-09-20-pf-wrapper-silent-wrong-context-and-address-blind-port-sweep.md —
read, other wrapper (ArgoCD template), FIXED; memory note on single-service zombie port-forwards (2026-08-10, Grafana)
describes the same failure for launchd-managed forwards. Similarity search: not run (hub route busy).

## What happened

- Alert `PublicEndpointDown` [critical], `job=blackbox-public-ui`, `https://frontend.3ai-talk.org/`, last status 502,
  firing since **2026-12-21 07:36 UTC**. Operator saw it on 2026-12-22.
- Claude, m4, 2026-12-22 11:36 UTC: `frontend.3ai-talk.org/` and `/healthz` → 502 from Cloudflare
  (`Error code: 502`); siblings argocd 200, grafana 302, keycloak 302.
- Hub m5 (through the operator's tmux pane; ssh from m4 to `m5-air.local` and its tailnet IP fails host-key
  verification):
  - `curl -H "Host: frontend.3ai-talk.org" http://127.0.0.2:80/` → `(52) Empty reply from server`.
  - Listener `127.0.0.2:18082` = `kubectl --context ubuntu-hostinger port-forward --address=127.0.0.2 svc/frontend
    18082:80 -n shopping-cart-apps`, pid 5332, age 1d23h; `curl http://127.0.0.2:18082/` → `(56) Connection reset by
    peer` (zombie: still listening, every connection reset).
  - Parent pid 35846 = launchd `com.k3d-manager.browser.hostinger-frontend-http` →
    `~/.local/share/k3d-manager/bin/frontend-browser-http.sh`: `while true; do … kubectl … port-forward … || sleep 2`
    (`:5-8`). It restarts the forward only when kubectl **exits**; a zombie never exits.
  - Hostinger side healthy: pod `frontend-57fd45d4cf-qp4d6` 1/1 Running, 0 restarts, age 2d2h; endpoint
    `10.42.0.168:8080`. (The pod is older than the forward, so this zombie did not follow a pod restart.)
- **Restore** (Claude, operator approval): `kill 5332` on m5; the loop started pid 37574 within 6 s; `18082` → 200, edge
  `127.0.0.2:80` → 200, public URL → 200 three times.

## Notes for the fix (triage)

- The loop needs a health check: probe `127.0.0.2:18082` every N seconds and kill the forward after M failures (the
  argocd wrapper template has a probe pattern, `scripts/etc/argocd/port-forward-wrapper.sh.tmpl`).
- The alert fired for ~28 hours without an automatic remedy. Candidate Hermes repair (ideas row "r11" family):
  detect "single public host 502 + its local forward resets" and propose restarting that one forward.
- Find who writes `frontend-browser-http.sh` (installed copy under `~/.local/share/k3d-manager/bin/`) before
  speccing.
