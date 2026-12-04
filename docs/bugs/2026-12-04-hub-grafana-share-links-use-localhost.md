# Hub Grafana public-dashboard share links point at localhost:3000, not grafana.3ai-talk.org

**Status:** OPEN — triaged, fix spec written (DRAFT, intents pending)
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04 (intent approval)
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked); `git grep -i "root_url|localhost:3000|share link" docs/bugs docs/issues` found `docs/bugs/v1.6.4-bugfix-grafana-tunnel-wrong-port.md` (read, different root cause: the tunnel's target port, not Grafana's generated URLs)
**Classified:** P2 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — broken share (and likely alert) links with a manual URL-replacement workaround
**Triage:** patch → v1.48.0 (operator 2026-12-04: "I do think we need to fix localhost issue"; the friend cannot open a localhost link)
**Branch:** k3d-manager-v1.48.0
**Risk:** low (one Helm values key on the hub; no code). Review: Neon alone.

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

## Fix spec (rev 1, 2026-12-04)

**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude.

### Proof of external behaviour

Captured by Claude on 2026-12-04:
- **Grafana `v12.4.15`** (tag commit `c951b497`), upstream source.
  - `public/app/features/dashboard/components/ShareModal/SharePublicDashboard/SharePublicDashboardUtils.ts:87-88`:
    ``generatePublicDashboardUrl = (accessToken) => `${getConfig().appUrl}public-dashboards/${accessToken}` ``.
  - `conf/defaults.ini:50,53,60`: `http_port = 3000`, `domain = localhost`,
    `root_url = %(protocol)s://%(domain)s:%(http_port)s/`.
  - The boot config's `appUrl` is `root_url`.
- **Live probe:** `curl https://grafana.3ai-talk.org/login`, 2026-12-04T04:24:06Z → boot data `"appUrl":"http://localhost:3000/"`
  and `"appSubUrl":""`, `version 12.4.15`.

### Change

In `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, add a `grafana."grafana.ini".server` block under
`grafana:` (after `env:`):

```yaml
  grafana.ini:
    server:
      domain: grafana.3ai-talk.org
      root_url: https://grafana.3ai-talk.org/
```

- The trailing slash and `https` are required: the share URL is `appUrl` + `public-dashboards/…`.
- Do not set `serve_from_sub_path`, `enforce_domain` or `protocol`. Grafana keeps serving HTTP on port 3000 behind the
  tunnel; only generated links change.

New `scripts/tests/plugins/observability_grafana_server_url.bats`, in the style of
`observability_grafana_persistence.bats` (yq), asserting:
- the hub `.grafana."grafana.ini".server` equals exactly `{"domain":"grafana.3ai-talk.org","root_url":"https://grafana.3ai-talk.org/"}`;
- the ACG values have no `.grafana."grafana.ini".server`, and their `grafana.ini` is still exactly
  `{"auth.anonymous":{"enabled":true,"org_role":"Viewer"}}`.

### What NOT to do

- Do not touch `kube-prometheus-stack-acg-values.yaml`, `cloudflared/config.yml`, `observability/istio.yaml`, the chart
  version or the image pin.
- Do not add `enforce_domain`, `serve_from_sub_path`, `protocol`, `cookie_secure` or any auth setting.

### Files

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | add `grafana."grafana.ini".server` (domain, root_url) |
| `scripts/tests/plugins/observability_grafana_server_url.bats` | new: hub value exact; ACG unchanged |

### Contract readers

- **`root_url` / `domain`** (Grafana `appUrl`).
  - **Writer:** the hub values file only. `git grep -n -i "root_url|GF_SERVER|appUrl" scripts/` found no other writer.
  - **Readers:** Grafana itself, for generated absolute links (public-dashboard share URLs, and any notification or
    reset link). No repo code reads it.
- **Unchanged neighbours** (they name the host, not `root_url`):
  - `scripts/etc/cloudflared/config.yml:15` (route);
  - `scripts/etc/observability/istio.yaml:23,52` (hosts);
  - `scripts/lib/acceptance/live.py:37` (`DEFAULT_GRAFANA_URL`, same host);
  - `scripts/lib/webhook/smoke.py:422` (POST to `/login`; Grafana redirects use `appSubUrl`, which stays empty).
- **ACG Grafana:** `kube-prometheus-stack-acg-values.yaml:45` has its own `grafana.ini` (anonymous auth). It is not
  served at this host and stays unchanged.

## Acceptance

```yaml
must:
  - id: M1
    text: The hub kube-prometheus-stack values set grafana."grafana.ini".server to exactly domain grafana.3ai-talk.org and root_url https://grafana.3ai-talk.org/.
  - id: M2
    text: After hub-deploy, the live Grafana boot config reports appUrl https://grafana.3ai-talk.org/, and a share link copied from the public-dashboard dialog opens logged out.
  - id: M3
    text: The ACG Grafana values are unchanged (grafana.ini is still only auth.anonymous), and no enforce_domain, serve_from_sub_path or protocol setting is added.   # invariant, green on pre-fix by design
must_not:
  - id: N1
    text: The hub Grafana never generates links on localhost.   # red on pre-fix (no server block: the exact-equality assert fails) and on a mutant root_url http://localhost:3000/
interface:
  - kube-prometheus-stack-values.yaml grafana."grafana.ini".server (domain, root_url); Grafana boot config appUrl
evidence:
  - id: E1
    kind: offline
    proves: [M1, M3, N1]
    command: Claude runs the new bats file plus observability_grafana_persistence.bats under bash 5 and bash 3.2 (clean env), red on pre-fix and on the localhost mutant, and helm template of kube-prometheus-stack 67.9.0 with the hub values showing [server] domain and root_url in the rendered grafana.ini
    intent: "Proves before deploy that the hub Grafana is told its public address, and that the ACG Grafana is left alone."
  - id: E2
    kind: live
    proves: [M2, N1]
    command: after promote, Claude reads https://grafana.3ai-talk.org/login boot data (appUrl https://grafana.3ai-talk.org/, read-only); the operator copies the TAIEX share link from Grafana's share dialog and opens it in a private window, pass or fail
    intent: "Shows that a share link copied from Grafana now starts with grafana.3ai-talk.org and opens for someone who is not logged in."
```

