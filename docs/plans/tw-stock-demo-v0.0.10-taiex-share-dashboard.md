# tw-stock-demo v0.0.10 — TAIEX-only dashboard with an MA5 signal, shareable by external link

**Status:** LANDED — tw-stock-demo@ce02251c (auto: land 2026-12-02; verify pending); intents approved; preconditions P1-P3 passed 2026-12-02; dispatch when a WIP slot frees (after v1.48.0 plan 1 lands)
**Approval:** operator, 2026-12-02 — "go with your recommendation" (option A: a TAIEX-only dashboard shared by Grafana
external link, instead of a dedicated guest Grafana)
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "approved" (rev 2 intent lines 1-3 and evidence intents E1-E3 as shown)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.10` (not yet cut); child A in k3d-manager (Grafana persistence)
**Filed:** 2026-12-02
**Risk:** medium — publishes a page from the hub to anyone holding the link (child A changes the hub Grafana's storage)

## Why

The operator's friend asked (2026-12-02 15:36, relayed): "我只要看加權指數, MA20 可以改成 MA5 嗎?" — they only watch
TAIEX and want the trend signal on MA5. The operator tried Grafana's **Share externally** on the main dashboard and got
two warnings (screenshot, 2026-12-02):

1. "Template variables are not supported" — the main dashboard's `code` variable; external shares cannot have one.
2. "Unsupported data sources … : ." — an empty list. No target in `dashboards/tw-stock-demo.json` (main `3866f608`,
   panels 1-11) has a `datasource` key or a `refId`; each inherits its panel's data source. Likely cause: the check reads
   targets and finds no name. **Not yet proved against Grafana v12.4.15** (precondition P1). Postgres and Prometheus
   are both supported data sources for external shares.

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

- Dashboard: `uid` `tw-stock-taiex`, title `加權指數 TAIEX — delayed data for demonstration`, `description`
  `"TAIEX daily K-line, turnover and an MA5 trend signal. Delayed data; demo, not investment advice."`, `time` `now-6M`
  → `now`, `refresh` `1m`, `timezone` `Asia/Taipei`, `graphTooltip` `1`, `schemaVersion` `41`, `templating.list` `[]`,
  `annotations.list` `[]`, `tags` `["tw-stock-demo"]` (the main dashboard's settings, `dashboards/tw-stock-demo.json:4,929-930`).
- **Every panel and every target** has `"datasource": {"type": "grafana-postgresql-datasource", "uid": "tw-stock-pg"}`
  and every target has a `refId` (`"A"`). No other data source anywhere in the file.
- **Panel 1 — TAIEX K-line** and **panel 2 — TAIEX turnover (億元)**: the main dashboard's panels 8 and 9 after Change 3,
  equal on every key except `id`, `gridPos`, and panel 1's `description`, which drops the clause "the code picker does not
  change it" (no picker here): `"Times are Taipei time (UTC+8); Grafana's time picker shows this zone as CST. TAIEX in
  index points, not NT$."`. Targets, including `datasource` and `refId`, are strictly equal, so the trading-day axis fix
  (`tw-stock-demo-v0.0.10-kline-trading-day-axis.md`), made on panels 8-9, must be made here too or the test fails.
- **MA5 signal SQL** (panels 3 and 4 share it; the worker proves it with `make test-sql`): from `index_bar WHERE code =
  'TAIEX'`, ordered by `trade_date`, compute **over the full series first**, then filter:
  - `ma5 = avg(close) OVER (ORDER BY trade_date ROWS BETWEEN 4 PRECEDING AND CURRENT ROW)`,
    `n = row_number() OVER (ORDER BY trade_date)`, `ma5_prev = lag(ma5, 1)` (previous trading day).
  - Columns: `trade_date` as `to_char(trade_date, 'YYYY-MM-DD')` (text), `close`, `ma5` (`round(ma5, 2)` when `n >= 6`
    else NULL), `position` (`均線上` close > ma5, `均線下` close < ma5, `貼近均線` equal; NULL when `n < 6`),
    `ma5_direction` (`往上` ma5 > ma5_prev, `往下` <, `持平` =; NULL when `n < 6`), `signal` (`資料不足` when `n < 6`;
    `偏多` above and rising; `偏空` below and falling; otherwise `整理`).
  - Panel 3 keeps the latest row; panel 4 the latest 10 rows, newest first. `LIMIT` applies **after** the window
    functions (a CTE), so all 10 rows of a long series carry real values.
  - Targets: `rawQuery: true`, `format: "table"`.
- **Panel 3 — 均線趨勢 MA5 (加權指數)** `stat`, coloured the way the main dashboard's tile is (panel 11,
  `dashboards/tw-stock-demo.json:875-915`): `fieldConfig.defaults.mappings` = the main dashboard's `SIGNAL_MAPPINGS`
  (red 偏多, green 偏空, gray 整理, transparent 資料不足), `options` `{"reduceOptions": {"values": false, "calcs":
  ["lastNotNull"], "fields": "/^signal$/"}, "textMode": "value", "colorMode": "background", "graphMode": "none",
  "justifyMode": "center"}`. `description` `"MA5 signal: price vs its 5-day average, and that average vs the previous
  trading day. Faster than MA20, so it changes often. Demo, not investment advice."`
- **Panel 4 — 近10個交易日** `table`: Date, Close, MA5, Price vs MA5, MA5 direction, Signal. Overrides: display names;
  `decimals: 2` and `unit: "locale"` on Close and MA5 (index points above 20,000); on `signal`,
  `custom.cellOptions: {"type": "color-background"}` with `SIGNAL_MAPPINGS`. `description` `"The last 10 trading days of
  the MA5 signal, newest first. Demo, not investment advice."`
- Layout: panel 1 `{x 0, y 0, w 24, h 9}`, panel 2 `{x 0, y 9, w 24, h 4}`, panel 3 `{x 0, y 13, w 8, h 11}`, panel 4
  `{x 8, y 13, w 16, h 11}` (header plus 10 rows without scrolling; the main 11-row table uses `h 13`).

## Change 2 — ship it as a ConfigMap (tw-stock-demo)

`kustomization.yaml` `configMapGenerator`: add `tw-stock-taiex-dashboard` from `tw-stock-taiex.json=dashboards/tw-stock-taiex.json`,
`disableNameSuffixHash: true`, label `grafana_dashboard: "1"` (the hub Grafana sidecar picks up that label, as it does
`tw-stock-demo-dashboard-v2`). `README.md` feature list and `docs/operations.md`: the TAIEX dashboard and how the operator
shares it.

## Change 3 — main dashboard targets name their data source (tw-stock-demo)

`dashboards/tw-stock-demo.json`: every target gets its panel's `datasource` object (the key is absent today) and a
`refId` (`"A"`); the `Low` annotation's `target` gets the annotation's data source too. Nothing else changes. Whether this
clears the empty "Unsupported data sources" banner is precondition P1; whether external shares need `refId` is checked
there too. (The variable warning stays: that is by design.)

## Child A — persist the hub Grafana's database (k3d-manager)

`scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` `grafana:` (chart `kube-prometheus-stack` 67.9.0,
`scripts/etc/argocd/applicationsets/observability.yaml:18`; Grafana subchart 8.8.2, read by Claude with `helm pull`,
2026-12-02):

- `persistence: {enabled: true, type: pvc, size: 1Gi, accessModes: [ReadWriteOnce]}` on the default StorageClass.
- `initChownData: {enabled: false}`. With persistence on, the subchart adds `init-chown-data`
  (`templates/_pod.tpl:30`), running as root (`runAsUser: 0`) from `busybox:1.31.1` with no digest pin, against the
  repo's image-pin rule. The Grafana pod already runs as 472 with `fsGroup: 472` (`values.yaml:146-150`); precondition
  P2 proves the `local-path` volume is writable that way.
- `deploymentStrategy: {type: Recreate}` (an RWO volume cannot be mounted by the old and new pod at once).
  **Transition risk:** the ApplicationSet syncs with `ServerSideApply=true` (`observability.yaml:88`); the live
  Deployment has `strategy.rollingUpdate` set, and a server-side patch to `type: Recreate` that leaves it set is rejected
  ("may not be specified when strategy type is 'Recreate'"). Precondition P3 decides: set `rollingUpdate: null` in the
  values if the render keeps it, or the operator runs a one-time `kubectl -n monitoring patch deployment
  kube-prometheus-stack-grafana --type=json -p '[{"op":"remove","path":"/spec/strategy/rollingUpdate"}]'` before the
  sync. Either way the operator checks `argocd app diff`/sync status after the hub deploy.
- The ACG values file is not touched. The rotator (`grafana-credential-rotator.yaml:124-127`: restart, then
  `grafana cli admin reset-admin-password --password-from-stdin`) works on a persisted database. A `Recreate` restart
  means 10-20 s of Grafana downtime; the rotator waits up to 5 min, `bin/hub-restore:248-253` polls 15 s.

## Preconditions (before dispatch; Claude, read-only)

- **P1 — Grafana v12.4.15 share checks:** from the Grafana source at tag `v12.4.15` (or a throwaway local
  `grafana/grafana:12.4.15` container on m4, not the hub): what the "Unsupported data sources" alert reads, and whether
  target-level `datasource` (and `refId`) clears it; whether public-dashboard queries need `refId`. Record file:line.
  If target `datasource` does not clear it, Change 3 drops the warning claim and keeps only the `refId`/datasource
  hygiene the share needs.
- **P2 — local-path writability:** the hub's `kube-system/local-path-config` setup script and the volume mode it creates,
  showing UID 472 / GID 472 can write a new PVC without a root chown. If not, child A pins a digest-pinned init image
  instead and documents why root is needed.
- **P3 — strategy render:** `helm template` of the hub values at 67.9.0 with child A, showing whether
  `strategy.rollingUpdate` is emitted, and the live Deployment's `spec.strategy`.

## Precondition results (Claude, read-only, 2026-12-02)

- **P1 passed.** Grafana `v12.4.15`, `public/app/features/dashboard-scene/sharing/public-dashboards/utils.ts:41-50`
  (`panelDatasourceTypes`) collects `q.datasource?.type ?? ''` per **query**; `getUnsupportedDashboardDatasources`
  (`:9-24`) flags any type not in `supportedDatasources`, so a query without `datasource` adds `''` and the alert reads
  ": ." (`ShareAlerts.tsx:27-28`). `SupportedPubdashDatasources.ts:51,87` include `grafana-postgresql-datasource` and
  `prometheus`. Change 3 (target `datasource`) clears the banner. `refId` is kept as hygiene; not proved required.
- **P2 passed.** Hub `kube-system/local-path-config` setup: `mkdir -m 0777 -p "${VOL_DIR}"`; StorageClass `local-path`
  (default, `rancher.io/local-path`). UID/GID 472 can write a new PVC without a root chown, so `initChownData: false` stands.
- **P3 result.** `helm template` of 67.9.0 with the hub values plus child A: Deployment `strategy: {type: Recreate}` (no
  `rollingUpdate`), no init containers, PVC `kube-prometheus-stack-grafana` 1Gi on the default class; without child A:
  `RollingUpdate`, `emptyDir`. Live hub Deployment: `{"rollingUpdate":{"maxSurge":"25%","maxUnavailable":"25%"},"type":"RollingUpdate"}`.
  So the server-side apply needs the one-time operator patch (remove `/spec/strategy/rollingUpdate`) before the first sync
  with child A, then the sync; Claude checks sync status after.

## Operator steps (live, after the hub deploy)

1. Grafana → `加權指數 TAIEX` → Share → Share externally → confirm no warning → copy the link → send it to the friend.
2. After child A, a later Grafana restart (or the rotator's) must leave the link working; Claude checks it (E3).
3. After a full hub rebuild (`bin/hub-restore` recreates the cluster and its PVC), turn the share on again and send the new link.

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
    text: "tw-stock-taiex.json: uid tw-stock-taiex, dashboard settings as Change 1 (timezone Asia/Taipei, graphTooltip 1, schemaVersion 41, empty templating and annotations), 4 panels as Change 1; every panel and every target has a datasource dict equal to tw-stock-pg and every target a refId; no other data source"
  - id: M2
    text: "panels 1-2 equal the main dashboard's panels 8-9 on every key except id, gridPos and panel 1's description (code-picker clause removed); targets strictly equal"
  - id: M3
    text: "MA5 SQL per Change 1 on crafted series: n=5 gives 資料不足 with NULL ma5/position/direction, n=6 gives a real signal; 偏多/偏空/整理, 貼近均線 when close = ma5, 持平 when ma5 = ma5_prev; a series that separates lag 1 from lag 2; a 15-row series returns 10 rows newest first, all with non-NULL ma5/position/direction; trade_date is text; daily_bar TAIEX rows and non-TAIEX index_bar rows are ignored"
  - id: M4
    text: "kustomize build has ConfigMap tw-stock-taiex-dashboard with label grafana_dashboard=1 and no name hash"
  - id: M5
    text: "every target of the main dashboard has its panel's datasource dict and a refId; the Low annotation target has a datasource"
  - id: M6
    text: "child A: the rendered hub Grafana Deployment mounts a PVC at /var/lib/grafana, strategy Recreate with no rollingUpdate, and no init-chown-data container"
must_not:
  - id: N1
    text: "the TAIEX dashboard has a template variable, a target without a datasource dict (missing or null), or any data source except tw-stock-pg"
    red_on_prefix: "the file does not exist before the change; mutants (add a variable; delete one target's datasource key; set one to null; add prometheus) each fail the test"
  - id: N2
    text: "the TAIEX K-line or turnover drifts from the main dashboard's panels 8-9"
    red_on_prefix: "mutants changing one key of panel 8 (an override) and one of panel 9, without the same change in panels 1-2, each fail the M2 test"
  - id: N3
    text: "the main dashboard changes beyond target datasource, refId and the annotation datasource"
    red_on_prefix: "diff-time check by Claude before land, not a committed test: the main dashboard with those keys removed equals origin/main's; a mutant editing any other key fails the check"
  - id: N4
    text: "a main-dashboard target lacks a datasource dict or refId"
    red_on_prefix: "today's dashboards/tw-stock-demo.json has no datasource key and no refId on any target, so the new test is red before Change 3 (the test fails on a missing key as well as on null)"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, N1, N2, N4]
    kind: offline
    command: "Claude: make test-all in tw-stock-demo (pyflakes 3.2.0 venv), new tests red on pre-change, mutants named in N1, N2 applied (count asserted) and caught; N3 diff check against origin/main"
    intent: "The tests fail if the shared dashboard could reach any data except TAIEX, if its charts drift from the main ones, if the MA5 signal is computed wrongly, or if the main dashboard changes beyond the data-source fix."
  - id: E2
    proves: [M6]
    kind: offline
    command: "Claude: helm template of kube-prometheus-stack 67.9.0 with the hub values shows the Grafana PVC at /var/lib/grafana, strategy Recreate without rollingUpdate, no init-chown-data; the ACG values render unchanged; P1-P3 results recorded"
    intent: "The hub Grafana will keep its database, including the share, across restarts, without a root init container; ACG clusters are unaffected."
  - id: E3
    proves: [M1, M6]
    kind: live
    command: "After the operator's hub deploy and share: Claude, read-only: the public dashboard page returns 200 with no cookie; POST /api/public/dashboards/<accessToken>/panels/<id>/query returns data for panels 1-4; an anonymous POST /api/ds/query naming uid loki returns 401; after the next Grafana restart the same link and panel queries still work. The operator confirms the share dialog showed no warning."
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
- A full hub rebuild resets Grafana's PVC: the share must be turned on again and a new link sent.
- The trading-day axis (weekend and holiday gaps) arrives with that plan; until then the shared K-line has the same gaps
  as the main one.

## Worker definition of done

Changes 1-3 in tw-stock-demo with tests; child A in k3d-manager as a separate dispatch. `make test-all` green. Last
message: diff summary, exact commands and counts.

## Neon rev 1 findings (2026-12-02) — all verified by Claude before applying

| Finding | Disposition |
|---|---|
| 1 blocker: stat panel given a table colour property | **Applied** (verified panel 11 options at main `3866f608`): stat `colorMode: background` + mappings; `cellOptions` moved to panel 4 |
| 2 blocker: persistence turns on root `init-chown-data` (`busybox:1.31.1`, no digest) | **Applied** (verified `_pod.tpl:30`, `values.yaml:447-475` in subchart 8.8.2): `initChownData.enabled: false`; precondition P2 |
| 3 blocker: SSA rejects RollingUpdate → Recreate while `rollingUpdate` is set | **Applied** (verified `ServerSideApply=true` at `observability.yaml:88`): transition handling + precondition P3 |
| 4 blocker: targets have no `datasource` key (not `null`); no `refId`; claim unproved | **Applied** (verified, all 11 panels): Change 3, M5, N4 test missing and null; precondition P1 |
| 5 should: dashboard timezone, tooltip, schema, description missing | **Applied** |
| 6 should: SQL columns, formats, LIMIT-after-window, descriptions underspecified | **Applied**: Change 1 SQL section, M3 cases |
| 7 should: M2 exempted target datasource; panel 8 description mentions the picker | **Applied** (verified description text) |
| 8 should: panel 4 too short for 10 rows | **Applied**: h 11 |
| 9 should: N3 must not be a committed test | **Applied**: diff-time check |
| 10 should: E3 should hit public panel query endpoints | **Applied** |
| 11 nit: hub rebuild still loses the share | **Applied**: known gap + operator step 3 |

## Live result (2026-12-03)

- Share recreated by the operator after child A (fresh Grafana database). Grafana prints the link with its configured
  address (`http://localhost:3000/...`), but the same share is public at
  `https://grafana.3ai-talk.org/public-dashboards/<token>` through the existing Cloudflare tunnel ingress
  (`scripts/etc/cloudflared/config.yml`: `grafana.3ai-talk.org` -> `127.0.0.1:3001`). Claude first told the operator the
  link could not reach the friend; that was wrong — corrected the same hour after reading the tunnel config.
- **E3 (Claude, read-only, from m4 via the public hostname, no cookies, 2026-12-03T12:52Z):** page 200; panels 1-4
  return data with a 6-month range (201, 201, 1, 10 rows; panel 2 fields `up_value,down_value`); anonymous
  `/api/ds/query` for uid loki, prometheus and tw-stock-pg all 401; anonymous `/api/datasources` 401. (A first run sent
  no time range and got 400 `invalidTimeRange`, which is the request, not the share.) Evidence: session scratchpad
  `taiex-e3.txt`.
- **Pending:** the restart half of E3 (link still works after a Grafana restart). Operator follow-up idea, not this plan:
  friends would like the main dashboard; it cannot be shared externally while it has the `code` variable (a variable-free
  copy would be a v0.0.11 stub item).
- **Reader check:** operator 2026-12-03 — "Friend confirmed he reach it" (the friend opened the public link).
