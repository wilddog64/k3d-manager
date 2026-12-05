# Hub Grafana public-dashboard share links point at localhost:3000, not grafana.3ai-talk.org

**Status:** LIVE-VERIFIED — `d40d1be8` via deploy/hub `962d8bcc` (2026-12-04 14:05Z): Grafana boot `appUrl` https://grafana.3ai-talk.org/ (was http://localhost:3000/); operator's share dialog gives https://grafana.3ai-talk.org/public-dashboards/7e83d1a6… after a page reload ("now it is correct"); login, health and port-forward unchanged
**Live evidence:** 2026-12-04 · run hub-promote/20261204T135652Z · env hub-m5-grafana-12.4.15 · scenario share-dialog-link-uses-grafana.3ai-talk.org · commit d40d1be8 · proves E2
**Fix commit:** d40d1be8
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked); `git grep -n -i -E "root_url|localhost:3000|share link" docs/bugs docs/issues` found `docs/bugs/v1.6.4-bugfix-grafana-tunnel-wrong-port.md` (read, different root cause: the tunnel's target port, not Grafana's generated URLs)
**Classified:** P2 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — broken share (and likely alert) links with a manual URL-replacement workaround
**Triage:** patch → v1.48.0 (operator 2026-12-04: "I do think we need to fix localhost issue"; the friend cannot open a localhost link)
**Branch:** k3d-manager-v1.48.0
**Risk:** low (one Helm values key on the hub; no code). Review: Neon alone.
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (reply to the E1/E2 intents sent 2026-12-04, before the Neon spec review returned; if the review changes an intent, it goes back for re-approval)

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

## Fix spec (rev 2, 2026-12-04)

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
`observability_grafana_persistence.bats` (yq). It asserts:
- the whole hub `.grafana."grafana.ini"` equals exactly
  `{"server":{"domain":"grafana.3ai-talk.org","root_url":"https://grafana.3ai-talk.org/"}}`. This also forbids
  `security.cookie_secure`, `auth.*`, `enforce_domain`, `serve_from_sub_path` and `protocol`.
- the hub `.grafana.env` has no key starting `GF_SERVER_`, since env takes precedence over `grafana.ini`.
- the ACG `.grafana."grafana.ini"` is still exactly `{"auth.anonymous":{"enabled":true,"org_role":"Viewer"}}`.
- **Positive controls:** a test copies both values files into `${BATS_TEST_TMPDIR}`,
  then runs the same assertions against each of these mutated copies and expects every one to fail:
  - hub `root_url: http://localhost:3000/`;
  - hub plus `security.cookie_secure: true`;
  - hub plus `server.enforce_domain: true`;
  - hub plus `env.GF_SERVER_ROOT_URL`;
  - ACG plus a `server` block.

  Put the assertion logic in one bats helper function that takes the two file paths, so the real files and the
  mutated copies run the same code.

**Accepted side effect:** Grafana Live's WebSocket (`/api/live/ws`) checks `Origin` against `root_url`, so Live
streaming over a localhost port-forward will be refused. Dashboards, login and the API still work there. Nothing in this
repo uses Grafana Live.

**Worker gate** (no network, so no `helm template`): clean-env `bats` on the four `observability_grafana_*.bats` files
(`server_url`, `persistence`, `plugins`, `image`) under bash 5 and bash 3.2, plus `git diff --check`. Claude runs
`helm template`, pre-fix red and the mutants in E1.

### What NOT to do

- Do not touch `kube-prometheus-stack-acg-values.yaml`, `cloudflared/config.yml`, `observability/istio.yaml`, the chart
  version or the image pin.
- Do not add `enforce_domain`, `serve_from_sub_path`, `protocol`, `cookie_secure` or any auth setting.

## Files

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | add `grafana."grafana.ini".server` (domain, root_url) |
| `scripts/tests/plugins/observability_grafana_server_url.bats` | new: whole hub `grafana.ini` exact, no `GF_SERVER_*` env, ACG unchanged, positive controls |
| `scripts/tests/plugins/observability_grafana_persistence.bats`, `observability_grafana_plugins.bats`, `observability_grafana_image.bats` | read only; must stay green (they read `.grafana` in the same values files) |

### Contract readers

- **`root_url` / `domain`** (Grafana `appUrl`).
  - **Writer:** the hub values file only. `git grep -n -i -E "root_url|GF_SERVER|appUrl" scripts/ bin/ Makefile` found
    no other writer.
  - **Readers:** Grafana itself, for generated absolute links (public-dashboard share URLs, and any notification or
    reset link). No repo code reads it.
- **Unchanged neighbours** (they name the host, not `root_url`):
  - `scripts/etc/cloudflared/config.yml:15` (route);
  - `scripts/etc/observability/istio.yaml:23,52` (hosts);
  - `scripts/lib/acceptance/live.py:37` (`DEFAULT_GRAFANA_URL`, same host);
  - `scripts/lib/webhook/smoke.py:422` (POST to `/login`; Grafana redirects use `appSubUrl`, which stays empty).
- **ACG Grafana:** `kube-prometheus-stack-acg-values.yaml:45` has its own `grafana.ini` (anonymous auth). It is not
  served at this host and stays unchanged.
- **Readers of the rendered `grafana.ini` and the values files** (Neon rev 1 review):
  - `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml:127` runs
    `grafana cli --config /etc/grafana/grafana.ini`. It needs `[paths]` to survive; Helm deep-merges `grafana.ini`, and
    E1's `helm template` check proves it.
  - `scripts/etc/argocd/applicationsets/observability.yaml:19` passes the hub values file, and
    `observability-acg.yaml:33` passes the ACG file. No change.
  - `scripts/tests/plugins/observability_grafana_plugins.bats:3-4` (pins `.grafana.env` exactly),
    `observability_grafana_image.bats:3` and `observability_grafana_persistence.bats:3-4`. They must stay green.
  - `scripts/etc/prometheus/rules/public-endpoint-probes.yaml:23` (blackbox probe of `https://grafana.${CF_DOMAIN}/`) and
    `scripts/lib/webhook/smoke.py:599` (`/api/health`). Same host and paths; no change.

## Acceptance

```yaml
must:
  - id: M1
    text: The hub kube-prometheus-stack values set grafana."grafana.ini".server to exactly domain grafana.3ai-talk.org and root_url https://grafana.3ai-talk.org/.
  - id: M2
    text: After hub-deploy, the live Grafana boot config reports appUrl https://grafana.3ai-talk.org/, and a share link copied from the public-dashboard dialog opens logged out.
  - id: M3
    text: The ACG Grafana values are unchanged (grafana.ini is still only auth.anonymous); the hub adds no enforce_domain, serve_from_sub_path, protocol, cookie_secure or auth setting and no GF_SERVER_* env; the rendered grafana.ini keeps [paths].   # invariant, green on pre-fix by design; positive controls prove the asserts can fail
must_not:
  - id: N1
    text: The hub Grafana never generates links on localhost.   # red on pre-fix (no server block: the exact-equality assert fails) and on a mutant root_url http://localhost:3000/
interface:
  - kube-prometheus-stack-values.yaml grafana."grafana.ini".server (domain, root_url); Grafana boot config appUrl
evidence:
  - id: E1
    kind: offline
    proves: [M1, M3, N1]
    command: Claude runs the four observability_grafana_*.bats files under bash 5 and bash 3.2 (clean env); the new file red on pre-fix; the positive-control mutants (localhost root_url, cookie_secure, enforce_domain, GF_SERVER_ROOT_URL env, ACG server block) each red; and helm template of kube-prometheus-stack 67.9.0 with the hub values showing [server] domain and root_url, with [paths] still present, in the rendered grafana.ini
    intent: "Proves before deploy that the hub Grafana is told its public address, and that the ACG Grafana is left alone."
  - id: E2
    kind: live
    proves: [M2, N1]
    command: after promote, Claude reads https://grafana.3ai-talk.org/login boot data (appUrl https://grafana.3ai-talk.org/, read-only); the operator copies the TAIEX share link from Grafana's share dialog and opens it in a private window, pass or fail
    intent: "Shows that a share link copied from Grafana now starts with grafana.3ai-talk.org and opens for someone who is not logged in."
```

