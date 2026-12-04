# Hub Grafana public-dashboard share links point at localhost:3000, not grafana.3ai-talk.org

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked); `git grep -i "root_url|localhost:3000|share link" docs/bugs docs/issues` found `docs/bugs/v1.6.4-bugfix-grafana-tunnel-wrong-port.md` (read, different root cause: the tunnel's target port, not Grafana's generated URLs)
**Classified:** P2 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — broken share (and likely alert) links with a manual URL-replacement workaround

## What happened

On 2026-12-04, during the tw-stock-demo v0.0.13 live check, the operator reported that the share link Grafana gives
for the TAIEX public dashboard uses localhost, not the Cloudflare hostname.

Read-only on the hub (m5-air.local, 2026-12-04 ~04:20 UTC):
- `kubectl -n monitoring get cm kube-prometheus-stack-grafana` → `grafana.ini` `[server]` has only `domain = ''`, and no
  `root_url`.
- The `grafana` container has no `GF_SERVER_*` env.

Grafana's default `root_url` is `%(protocol)s://%(domain)s:%(http_port)s/`, so with an empty domain every generated
absolute URL starts with `http://localhost:3000/`. That includes the public-dashboard share URL, and likely also alert
and notification links.

The site is reached as `https://grafana.3ai-talk.org` (`scripts/etc/cloudflared/config.yml:15`,
`scripts/etc/observability/istio.yaml:23,52`, `scripts/lib/acceptance/live.py:37`). The Helm values
`scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` (`grafana:` at `:80`) set no `grafana.ini.server`.

Workaround: replace `http://localhost:3000` with `https://grafana.3ai-talk.org` by hand before sending a link. Any link
already sent unedited does not open for its recipient.

## Fix options (for triage)

- Set `grafana."grafana.ini".server.root_url: https://grafana.3ai-talk.org/` (and `domain: grafana.3ai-talk.org`) in
  the hub values only. The ACG values file serves a different host, so it needs its own value or none.
- Live check: the share dialog shows the 3ai-talk.org URL, and it opens logged out.
