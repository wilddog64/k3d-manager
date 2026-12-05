# Blind spec review brief — tw-stock-demo v0.0.10 TAIEX share dashboard (rev 1)

**Status:** review brief, 2026-12-02
**Repos:** k3d-manager (this worktree, read only); tw-stock-demo at `https://github.com/wilddog64/tw-stock-demo` `main` `3866f608` (read with `gh api` or a local clone at `/Users/cliang/src/gitrepo/personal/tw-stock-demo`, read only)
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "go with your recommendation" (option A; the intent lines in the spec are Claude's draft, not yet approved)
**Reviewer role:** blind, read-only; change no files

## Files

| File | Change |
|---|---|
| tw-stock-demo `dashboards/tw-stock-demo.json`, `kustomization.yaml`, `tests/test_assets.py`, `tests/test_sql.py`; k3d-manager `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml` | read only |

## Questions

1. Grafana 12.4.15 external (public) dashboards: are the spec's claims right — template variables unsupported; the empty
   "Unsupported data sources" list caused by target `datasource: null`; anonymous viewers limited to the saved panel
   queries? Cite Grafana source at v12.4.15.
2. Is the MA5 signal well defined (windows, lag 1, fewer-than-6 guard)? Any SQL edge case?
3. Child A: does the hub's pinned kube-prometheus-stack chart accept `grafana.persistence` and `grafana.deploymentStrategy`
   as written? Any risk to the rotator, `bin/hub-restore`, or dashboards on switching emptyDir → PVC?
4. Are N1-N4 red on pre-change as claimed, and is the evidence enough? Anything the friend would still see wrong?

## Output

Verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.

---

## The spec (inlined)

## tw-stock-demo v0.0.10 — TAIEX-only dashboard with an MA5 signal, shareable by external link

**Status:** DRAFT rev 1 — intents not approved; blind review not run
**Approval:** operator, 2026-12-02 — "go with your recommendation" (option A: a TAIEX-only dashboard shared by Grafana
external link, instead of a dedicated guest Grafana)
**Intent approved:** —
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.10` (not yet cut); child A in k3d-manager (Grafana persistence)
**Filed:** 2026-12-02
**Risk:** medium — publishes a page from the hub to anyone holding the link (child A changes the hub Grafana's storage)

## Why

The operator's friend asked (2026-12-02 15:36, relayed): "我只要看加權指數, MA20 可以改成 MA5 嗎?" — they only watch
TAIEX and want the trend signal on MA5. The operator tried Grafana's **Share externally** on the main dashboard and got
two warnings (screenshot, 2026-12-02):

1. "Template variables are not supported" — the main dashboard's `code` variable; external shares cannot have one.
2. "Unsupported data sources … : ." — an empty list. Every target in `dashboards/tw-stock-demo.json` has
   `"datasource": null` (read live from ConfigMap `stock-demo/tw-stock-demo-dashboard-v2`, 2026-12-02, panels 1-11) and
   inherits the panel's; the check reads the target and finds no name. Postgres and Prometheus are both supported.

A dedicated guest Grafana (option B) was set aside: a Viewer login on the hub Grafana could query every data source
(Loki logs, both Prometheus) through `/api/ds/query`, since Grafana OSS has no data-source permissions. An external share
runs only the queries saved in its own panels, so a TAIEX-only dashboard with no variable is both what the friend asked
for and the narrowest thing to publish.

**Found while specifying (Claude, read-only, 2026-12-02T23:44Z, ssh m5-air.local):** the hub Grafana
(`monitoring/kube-prometheus-stack-grafana`, `grafana/grafana:12.4.15@sha256:2894082f…`) keeps `/var/lib/grafana` on an
`emptyDir` (volume `storage`); no `GF_DATABASE_*` env. An external share is a row in that database, so every Grafana
restart (monthly credential rotator `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml:124` restarts it)
would delete the share and break the friend's link. Child A fixes that; it is enabling work for this plan.

## Intent lines (Claude's draft — operator: correct or approve)

1. **For:** the operator's friend, who watches only TAIEX and wants an MA5 trend signal, reading it from a link with no
   login; and the operator, who turns the share on.
2. **Must never:** let the shared page reach any data except TAIEX rows (no stock dropdown, no Prometheus, no Loki); change
   the main dashboard; or lose the link when Grafana restarts.
3. **Done when:** the friend opens the link without logging in and sees the TAIEX K-line, turnover, and the MA5 signal with
   its last 10 trading days; Grafana's share dialog shows no warning; and the link still works after a Grafana restart.

## Change 1 — new dashboard `dashboards/tw-stock-taiex.json` (tw-stock-demo)

- `uid` `tw-stock-taiex`, title `加權指數 TAIEX — delayed data for demonstration`, `time` `now-6M` → `now`, `refresh`
  `1m`, `templating.list` `[]`, `tags` `["tw-stock-demo"]`.
- **Every panel and every target** names its data source: `{"type": "grafana-postgresql-datasource", "uid":
  "tw-stock-pg"}`. No other data source anywhere in the file.
- **Panel 1 — TAIEX K-line** and **panel 2 — TAIEX turnover (億元)**: the main dashboard's panels 8 and 9, copied with
  only `id`, `gridPos` and target `datasource` changed. A test keeps them equal on every other key, so the v0.0.10
  trading-day axis fix (`tw-stock-demo-v0.0.10-kline-trading-day-axis.md`), made on panel 8, must be made here too or
  the test fails.
- **Panel 3 — 均線趨勢 MA5 (加權指數)** `stat`, the TAIEX signal on MA5 by the MA20 rule with these windows:
  `ma5 = avg(close) over the last 5 rows`; position `均線上` / `均線下` / `貼近均線` against MA5; MA5 direction against
  **the previous trading day's MA5** (`lag(ma5, 1)`); signal `偏多` (above and rising), `偏空` (below and falling),
  otherwise `整理`; `資料不足` while fewer than 6 rows. Colours: the main dashboard's `SIGNAL_MAPPINGS` (red 偏多,
  green 偏空, gray 整理, transparent 資料不足), `custom.cellOptions` `color-background`.
- **Panel 4 — 近10個交易日** `table`: the last 10 trading days, newest first: Date, Close, MA5, Price vs MA5, MA5
  direction, Signal (coloured as panel 3). Shows the friend how often MA5 flips.
- Layout: panel 1 `{x 0, y 0, w 24, h 9}`, panel 2 `{x 0, y 9, w 24, h 4}`, panel 3 `{x 0, y 13, w 8, h 6}`, panel 4
  `{x 8, y 13, w 16, h 6}`.
- SQL: panels 3 and 4 read only `index_bar WHERE code = 'TAIEX'`; the worker writes them and proves them with
  `make test-sql` on crafted series (above/rising, below/falling, mixed, fewer than 6 rows).

## Change 2 — ship it as a ConfigMap (tw-stock-demo)

`kustomization.yaml` `configMapGenerator`: add `tw-stock-taiex-dashboard` from `tw-stock-taiex.json=dashboards/tw-stock-taiex.json`,
`disableNameSuffixHash: true`, label `grafana_dashboard: "1"` (the hub Grafana sidecar picks up that label, as it does
`tw-stock-demo-dashboard-v2`). `README.md` feature list and `docs/operations.md`: the TAIEX dashboard and how the operator
shares it.

## Change 3 — main dashboard targets name their data source (tw-stock-demo)

`dashboards/tw-stock-demo.json`: each target's `"datasource": null` becomes its panel's data source object. Nothing else
changes; this removes the empty "Unsupported data sources" warning should the main dashboard ever be shared. (Its
variable warning stays: that is by design.)

## Child A — persist the hub Grafana's database (k3d-manager)

`scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` `grafana:`: `persistence: {enabled: true, type: pvc,
size: 1Gi, accessModes: [ReadWriteOnce]}` on the cluster's default StorageClass, and `deploymentStrategy: {type:
Recreate}` (an RWO volume cannot be mounted by the old and new pod at once). The ACG values file is not touched (ACG
clusters are ephemeral). The rotator's sequence (restart, then `grafana cli admin reset-admin-password
--password-from-stdin`, `grafana-credential-rotator.yaml:124-127`) works on a persisted database, so it is unchanged.
Proof required before dispatch: the chart version pinned for the hub accepts `grafana.persistence` and
`grafana.deploymentStrategy` (read the chart's `values.yaml` at the pinned tag).

## Operator steps (live, after the hub deploy)

1. Grafana → `加權指數 TAIEX` → Share → Share externally → confirm no warning → copy the link → send it to the friend.
2. After child A, a later Grafana restart (or the rotator's) must leave the link working; Claude checks it (E3).

## Files

| File | Change |
|---|---|
| tw-stock-demo `dashboards/tw-stock-taiex.json` | new (Change 1) |
| tw-stock-demo `dashboards/tw-stock-demo.json` | target data sources (Change 3) |
| tw-stock-demo `kustomization.yaml` | ConfigMap (Change 2) |
| tw-stock-demo `tests/test_assets.py`, `tests/test_sql.py` | tests below |
| tw-stock-demo `README.md`, `docs/operations.md`, `CHANGELOG.md` | docs |
| k3d-manager `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | child A |
| k3d-manager `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | pin bump after the PR merges (Claude) |

## Contract readers

- **ConfigMap label `grafana_dashboard: "1"`** — reader: the hub Grafana dashboard sidecar (kube-prometheus-stack
  defaults); writer: tw-stock-demo `kustomization.yaml:21-27` today, plus the new ConfigMap.
- **Dashboard uid `tw-stock-taiex`** — new; the external-share record keys on it, so it must never change once shared.
- **Hub Grafana `/var/lib/grafana`** (child A) — readers: Grafana itself; the rotator (`grafana-credential-rotator.yaml:124-127`,
  unchanged); `bin/hub-restore:249` (health check on `127.0.0.1:3001`, unchanged). Writers: Grafana.

## What NOT to do

- No template variable, no Prometheus or Loki data source, no `$code` in `tw-stock-taiex.json`.
- No change to the main dashboard beyond Change 3; MA20 stays the main trend signal.
- No public share created by code or API: the operator turns it on.
- Child A: no change to the ACG values file, the rotator, or Grafana's admin credential handling.

## Acceptance

```yaml
must:
  - id: M1
    text: "tw-stock-taiex.json: uid tw-stock-taiex, empty templating, 4 panels as Change 1, every panel and target names tw-stock-pg and no other data source"
  - id: M2
    text: "panels 1-2 equal the main dashboard's panels 8-9 except id, gridPos and target datasource"
  - id: M3
    text: "MA5 signal SQL gives 偏多 / 偏空 / 整理 / 資料不足 per Change 1 on crafted series; panel 4 returns the last 10 trading days newest first"
  - id: M4
    text: "kustomize build has ConfigMap tw-stock-taiex-dashboard with label grafana_dashboard=1 and no name hash"
  - id: M5
    text: "child A: the rendered hub Grafana Deployment mounts a PVC at /var/lib/grafana with strategy Recreate"
must_not:
  - id: N1
    text: "the TAIEX dashboard has a template variable, a target without a data source, or any data source except tw-stock-pg"
    red_on_prefix: "the file does not exist before the change; the test is red; mutants (add a variable; null a target datasource; add prometheus) each fail it"
  - id: N2
    text: "the TAIEX K-line drifts from the main dashboard's panel 8"
    red_on_prefix: "mutant changing one panel 8 key (e.g. an override) without the same change in panel 1 fails the M2 test"
  - id: N3
    text: "the main dashboard changes beyond target data sources"
    red_on_prefix: "invariant control: the main dashboard with all target datasource keys removed equals origin/main's; a mutant editing any other key fails"
  - id: N4
    text: "a main-dashboard target has a null data source"
    red_on_prefix: "today's dashboards/tw-stock-demo.json has null target datasources, so the new test is red before Change 3"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    kind: offline
    command: "Claude: make test-all in tw-stock-demo (pyflakes 3.2.0 venv), new tests red on pre-change, mutants named in N1-N3 applied (count asserted) and caught"
    intent: "The tests fail if the shared dashboard could reach any data except TAIEX, if its K-line drifts from the main one, or if the main dashboard changes beyond the data-source fix."
  - id: E2
    proves: [M5]
    kind: offline
    command: "Claude: helm template of the hub kube-prometheus-stack values at the pinned chart version shows the Grafana PVC, the volume at /var/lib/grafana and strategy Recreate; the ACG values render unchanged"
    intent: "The hub Grafana will keep its database, including the share, across restarts; ACG clusters are unaffected."
  - id: E3
    proves: [M1, M5]
    kind: live
    command: "After the operator's hub deploy and share: Claude, read-only, opens the external link with no cookie (200, 4 panels return data); an anonymous POST /api/ds/query naming uid loki returns 401; then after the next Grafana restart the same link still returns 200. The operator confirms the share dialog showed no warning."
    intent: "The friend can open the link without logging in and sees TAIEX only; nothing else is reachable anonymously; the link survives a Grafana restart."
interface:
  - "dashboard uid tw-stock-taiex (stable once shared)"
  - "ConfigMap stock-demo/tw-stock-taiex-dashboard, label grafana_dashboard=1"
```

## Known gaps

- MA5 direction uses a 1-day lag (MA20 uses 5). Faster, so it flips often; that is what was asked. Confirm with the friend
  after the first week.
- Anyone holding the link can view the page. It shows public, delayed TAIEX data only. The operator can revoke the
  share in Grafana at any time; a new link is then needed.
- The trading-day axis (weekend and holiday gaps) arrives with that plan; until then the shared K-line has the same gaps
  as the main one.

## Worker definition of done

Changes 1-3 in tw-stock-demo with tests; child A in k3d-manager as a separate dispatch. `make test-all` green. Last
message: diff summary, exact commands and counts.
