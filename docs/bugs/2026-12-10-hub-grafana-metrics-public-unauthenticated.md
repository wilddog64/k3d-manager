# Hub Grafana `/metrics` is public and unauthenticated on the internet

**Status:** OPEN — found by Claude 2026-12-10 ~18:52 PST (read-only probe from m4) while specifying the off-host hub watch
**Priority:** P2 (proposed; Neon classifies; security track) — information disclosure: exact Grafana build and
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unauthenticated public information disclosure of build versions and internal counters; no credentials exposed."
internal counters to anyone, which narrows CVE targeting; no credential or data exposure seen
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Waiting on:** investigation — since 2026-12-10
**Prior art:** not run (embeddings store unreachable); grep of docs/bugs and docs/security for public Grafana metrics
found no match

## What happened

```
$ curl -sS -o /dev/null -w '%{http_code}' https://grafana.3ai-talk.org/metrics      -> 200 (no credentials)
$ curl -sS https://grafana.3ai-talk.org/metrics | grep -c '^# HELP'                -> 468
grafana_build_info{branch="release-12.4.15#patched",edition="oss",goversion="go1.26.10",revision="22e86c4f...",version="12.4.15"} 1
grafana_stat_totals_dashboard 44
response headers: server: cloudflare (served through the Cloudflare tunnel)
```

`https://argocd.3ai-talk.org/metrics` returns 404, so this is specific to Grafana. The tunnel route
(`scripts/etc/cloudflared/config.yml:15-16`) forwards every path, while `bin/k3dm-webhook:2172` tells users "only root
path "/" is exposed": that text is wrong too.

## Cause (to confirm)

Grafana serves `/metrics` by default with no authentication (`[metrics] enabled = true`, no
`basic_auth_username`), and the Cloudflare tunnel route for `grafana.3ai-talk.org` forwards every path.

## Fix direction (for the fix spec)

- Find the readers first: does the hub Prometheus scrape Grafana's `/metrics` in-cluster? If so, keep the in-cluster
  path and block only the public one.
- Options: a tunnel ingress rule returning 404 for `grafana.3ai-talk.org/metrics`; or Grafana metrics basic auth
  (credential from Vault via ESO) with the scrape updated; or both.
- Keep `/api/health` public and returning 200: the off-host hub watch (`docs/plans/v1.50.0-hub-offsite-watch.md`)
  probes it.
- Add the path to `scripts/tests/bin/test_cloudflare_posture.py` so a regression is caught offline.
- Sweep the other public hostnames for `/metrics`, `/debug/pprof` and `/api/v1/status` in the same pass.
