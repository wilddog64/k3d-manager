# tw-stock-demo v0.0.11 — child A: install the Business Charts (ECharts) plugin on the hub Grafana

**Status:** LANDED — eb7321a6 (auto: land 2026-12-03; verify pending); ready for dispatch
**Parent:** `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (rev 2c; the parent's contract is inlined below)
**Intent approved:** operator, 2026-12-03
**Intent approval words:** "approved" (parent I1-I6, E1-E6; I5 as updated in rev 2c)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`
**Implementer:** Luna (codex). **Verifier:** Claude.
**Enabling work:** rides with the parent (no k3d-manager WIP slot, no cap count).
**Risk:** medium (live effect only after the operator's hub deploy)

## Why

The friend who reads the shared TAIEX dashboard asked twice (2026-12-01 "看K線每四五根就會空白兩根"; 2026-12-03
"X軸用資料裡的日期就不會有空格了"): the X-axis should step through the trading dates in the data, one slot per date,
with no weekend or holiday gaps, the way Taiwan charting tools draw it. Grafana's built-in candlestick and time-series
panels only draw a calendar time axis, so every weekend and market holiday shows as an empty slot. The data is correct;
the axis type is the problem.

## Proof (prove external behaviour before dispatch)

All on **m4**, 2026-12-03, a throwaway local stack (nothing touched the hub): Docker 29.8.2 (OrbStack);
`grafana/grafana:12.4.15@sha256:2894082f6cf7081aefdc1389265c04000812309208c190d75e8c65f7a30e4b7e` (the hub's exact
image; `/api/health` reported `12.4.15`, commit `22e86c4f`); `postgres:17-alpine`, a synthetic `index_bar` table with
63 weekday-only rows 2026-09-01..2026-11-27 and one holiday (2026-10-09) removed; headless Chromium via Playwright
1.65.3.

| # | Question | Result |
|---|---|---|
| P1 | Does the hub image load `volkovlabs-echarts-panel@7.3.0`? | Yes: `/api/plugins/.../settings` → `version 7.3.0, signature valid, signatureType community`. Plugin `LICENSE` is Apache 2.0; grafana.com lists the publisher as Grafana Labs (`github.com/grafana/business-charts`); 7.3.0 published 2026-11-03, `grafanaDependency >=12.3.0` |
| P2 | Does an ECharts candlestick with `xAxis.type: 'category'` from the SQL's date strings draw gap-free inside a **public dashboard** (external share), with no login? | Yes. Public panel query API returned 63 rows for each panel; the Playwright render of `/public-dashboards/<token>` drew the ECharts panel with consecutive candles (09/25, 09/26, 09/29: weekend skipped; 10/08 → 10/12 holiday skipped), MA lines, 0 console errors. Screenshot: [`docs/tw-stock-demo/evidence/2026-12-03-trading-day-axis-proof-public-share.png`](../tw-stock-demo/evidence/2026-12-03-trading-day-axis-proof-public-share.png) (panel 1 = today's built-in candlestick with gaps, the control; panel 3b = the ECharts K-line) |
| P3 | Control: is the headless render method able to show a working share? | Yes: the same script rendered the hub's live TAIEX share (`grafana.3ai-talk.org/public-dashboards/1284…`) with all 4 panels (2 canvases, 0 errors). Plain `chrome --headless --screenshot` drew an empty page for both, so it is not a valid method |
| P4 | Built-in alternative: does the bar chart with a string date field give a category axis? | Yes (panel 2 in the screenshot, gap-free). Kept as the fallback for the bar panels only; it cannot draw candles |
| P5 | How does the pinned chart (kube-prometheus-stack 67.9.0, Grafana subchart 8.8.2) pass plugins? | `grafana.plugins: [...]` renders `GF_INSTALL_PLUGINS` from the chart ConfigMap; the 12.4.15 image logs `GF_INSTALL_PLUGINS is deprecated. Use GF_PLUGINS_PREINSTALL or GF_PLUGINS_PREINSTALL_SYNC`. `grafana.env: {GF_PLUGINS_PREINSTALL: "volkovlabs-echarts-panel@7.3.0"}` renders as a plain env var on the Grafana container (`helm template`, no conflict with existing values) |
| P6 | What happens when grafana.com is unreachable at start? | `GF_PLUGINS_PREINSTALL_SYNC` with `--network none` and an empty data dir: Grafana **exits 1** (`Failed to install plugins ... dial tcp`). With the plugin already on the data volume, the sync form starts. The async form (`GF_PLUGINS_PREINSTALL`) logs install failures and keeps serving (seen for the image's own default async preinstall under `--network none`). The hub's `/var/lib/grafana` is the PVC from v0.0.10 child A, so the plugin persists across restarts |

## Design decisions (from the parent; D2 governs this child)

- **D1. Plugin, not a workaround.** Only a plugin draws candles on a category axis (P2, P4). Business Charts 7.3.0 is
  signed, Apache-2.0 and Grafana Labs-published (P1). Pin the exact version; Grafana verifies the signature at load.
- **D2. Async preinstall via `grafana.env`.** `GF_PLUGINS_PREINSTALL` (not the deprecated `plugins:` list, and not the
  `_SYNC` form, which turns a grafana.com outage into a Grafana crash loop, P6). Cost: on a first install without
  network, the six panels show "Panel plugin not found" until the next start with network; the PVC keeps it after that.
- **D3. Same chart code everywhere, kept as files.** Two ECharts option scripts, `dashboards/echarts/kline.js` and
  `dashboards/echarts/bars.js`, are the single source; each panel's `options.getOption` is that file's text, and a test
  asserts the match. No build step.
- **D4. "Low" marker.** The dashboard annotation "Low" (filter `ids: [1]`) cannot render on a plugin panel. `kline.js`
  draws an ECharts `markPoint` on the lowest `low` in the range, labelled `Low <value>`, and the annotation is removed.
  Because the script is shared, the TAIEX K-line gets the marker too. **Decided 2026-12-03** (friend, relayed by the
  operator): "有是最好, 不是每根K線都顯示, 只顯示波段低點, 沒有也沒關係" — one marker at the period low on both K-lines;
  no `low_marker` gate. Friend: "可顯示波段低點的話應該也可以顯示高點"; operator 2026-12-03 chose "Add period high": each
  K-line also marks the highest `high` in the range (`High <value>`). Marking every swing low/high is the next release.
- **D5. Time range in SQL.** A time axis let Grafana clip a full-history query; a category axis draws every row, so each
  query filters with `$__timeFilter(trade_date)` in the **outer** select, after the window functions, so MAs at the left
  edge still use earlier days (I2).
- **D6. Panel ids, positions and the share stay.** Panel ids, `gridPos`, titles and descriptions are unchanged; the
  share is keyed by dashboard uid `tw-stock-taiex`, so its URL survives (I3).
- **D7. Number formats move into the scripts.** The plugin ignores `fieldConfig`, so formats are set in JS: K-line
  axis and tooltip `toLocaleString` with 2 decimals; bars 0 decimals with thousands separators; no currency symbol in
  either (TAIEX is index points; the stock K-line loses its `NT$` prefix, accepted). `grid.left: 80` in both scripts so
  a 10-character volume label (`45,000,000`) is not clipped.
- **D8. Date labels.** Data stays `YYYY-MM-DD`; axis labels show `MM/DD`, except the first label and the first label
  of a new year show `YYYY/MM/DD`; `axisLabel.hideOverlap: true` for ~125 bars at 6 months; tooltip shows the full date.
- **Known limits (accepted):** plugin panels do not join Grafana's shared crosshair (`graphTooltip: 1`), so hovering the
  K-line no longer moves a crosshair on the volume panel; X positions still line up because both scripts use the same
  grid margins. Drag-to-zoom on the panel is gone (the time picker still works). The dashboard's `graphTooltip: 1`
  stays but no longer affects the six panels.

## Threat model (the plugin runs dashboard JavaScript)

Business Charts runs `options.getOption` with `new Function('context', ...)` in the Grafana page (business-charts
v7.3.0 `src/components/EchartsPanel/EchartsPanel.tsx:174-176`, per Fable's review; `context` exposes `locationService`,
`eventBus`, `replaceVariables`). So:

- **Who can supply code:** whoever merges dashboard JSON to tw-stock-demo `main` (ArgoCD syncs the ConfigMaps; the
  sidecar's `allowUiUpdates: false` keeps provisioned dashboards read-only in the UI), and, after child A, any hub
  Grafana Editor on any dashboard. The hub has one operator and no other Editors; this spec adds none.
- **Who runs it:** every viewer, including the operator's logged-in admin session and anonymous share viewers.
  Anonymous viewers cannot inject code; they only run the reviewed scripts.
- **Control:** the scripts are reviewed files (`dashboards/echarts/*.js`) and a test bans `fetch`, `XMLHttpRequest`,
  `WebSocket`, `document.`, `window.`, `locationService`, `eventBus`, `eval`, `Function(` and `import(`; tooltips use
  `renderMode: 'richText'` or format only numbers and dates, never database text as HTML.
- **Later:** turning on Grafana's CSP would need `unsafe-eval` for this plugin; no CSP is set today
  (`kube-prometheus-stack-values.yaml` `grafana.ini` has no `content_security_policy`).

## Changes

### Change A1 — `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, under `grafana:`

Add (after `deploymentStrategy:`):

```yaml
  env:
    GF_PLUGINS_PREINSTALL: "volkovlabs-echarts-panel@7.3.0"
```

No other key changes. `kube-prometheus-stack-acg-values.yaml` is not touched.

### Change A2 — `scripts/tests/plugins/observability_grafana_plugins.bats` (new)

1. `.grafana.env` is exactly `{"GF_PLUGINS_PREINSTALL":"volkovlabs-echarts-panel@7.3.0"}` (yq, JSON form).
2. A function `forbidden_plugin_forms <file>` fails when `.grafana | has("plugins")` or `.grafana.env` has a
   `GF_PLUGINS_PREINSTALL_SYNC` or `GF_INSTALL_PLUGINS` key; it passes on the real values file.
3. The ACG values file has no `.grafana.env.GF_PLUGINS_PREINSTALL`.
4. Positive controls for 2, one per forbidden form (loop, as in `observability_grafana_image.bats:32-49`): a scratch
   copy with `grafana.plugins`, then `GF_PLUGINS_PREINSTALL_SYNC`, then `GF_INSTALL_PLUGINS` added each makes the
   function fail; the fixture first asserts the scratch path is under `BATS_TEST_TMPDIR`.

## Files

| File | Change |
|---|---|
| `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` | A1 |
| `scripts/tests/plugins/observability_grafana_plugins.bats` | A2 (new) |
| `scripts/tests/plugins/observability_grafana_persistence.bats`, `observability_grafana_image.bats` | read-only: must stay green (they read the same file) |

## Rollout order (operator-run steps)

1. Child A lands on `k3d-manager-v1.48.0`; operator promotes (`make hub-deploy REF=<sha>`); Claude confirms the plugin
   is loaded on the hub (read-only: `/api/plugins/volkovlabs-echarts-panel/settings` → 7.3.0, signature valid).
2. Only then child B merges to tw-stock-demo `main` (ArgoCD syncs the dashboard ConfigMaps). Merging B first would show
   "Panel plugin not found" on six panels until step 1.

Rollback: revert B's merge (dashboards return to the built-in panels); A can stay (an unused plugin is harmless) or be
reverted and promoted.

## Contract readers

| Contract | Writer | Readers (grep, file:line) | What changes |
|---|---|---|---|
| Hub Grafana env `GF_PLUGINS_PREINSTALL` | `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml` (A1) | Grafana subchart deployment template (env rendered on the container, P5); new A2 bats. No other reader: `git grep GF_PLUGINS_PREINSTALL` and `git grep GF_INSTALL_PLUGINS` in k3d-manager return nothing today | New key |
| `.grafana` block of the hub values | same | `scripts/tests/plugins/observability_grafana_persistence.bats:8-24`, `observability_grafana_image.bats` (read keys under `.grafana`; unaffected, must stay green) | Sibling key added |

## What NOT to do

- Do not use `grafana.plugins:` or `GF_PLUGINS_PREINSTALL_SYNC`; do not install any other plugin; do not use an unpinned
  version or a download URL.
- Do not touch `kube-prometheus-stack-acg-values.yaml`, the dashboards, or anything on the hub; live steps are the operator's.
- Do not change any other key under `grafana:`.
- Do not edit the frozen run spec; a needed change to an unlisted file is reported, not made.

## Acceptance

```yaml
must:
  - id: M1
    text: Hub values set grafana.env.GF_PLUGINS_PREINSTALL to exactly "volkovlabs-echarts-panel@7.3.0"; no grafana.plugins, no _SYNC, no GF_INSTALL_PLUGINS; ACG values unchanged.
must_not:
  - id: N4
    text: The hub values do not use GF_PLUGINS_PREINSTALL_SYNC, grafana.plugins or GF_INSTALL_PLUGINS.   # mutant-proven: green on pre-fix (no keys); the A2 controls add each form and must go red
interface:
  - hub Grafana env GF_PLUGINS_PREINSTALL
evidence:
  - id: E1
    kind: offline
    proves: [M1, N4]
    command: bats scripts/tests/plugins/observability_grafana_plugins.bats scripts/tests/plugins/observability_grafana_persistence.bats scripts/tests/plugins/observability_grafana_image.bats (bash 5 and bash 3.2)
    intent: "The hub Grafana is told to install exactly one pinned plugin, in the way that cannot stop Grafana from starting; the sandbox clusters are untouched."
  - id: E4
    kind: live
    proves: [M1]
    by: Claude (read-only), after the operator's promote of child A
    command: poll GET /api/plugins/volkovlabs-echarts-panel/settings on the hub Grafana until it answers (async install, up to 5 minutes); new Grafana pod Ready with restarts 0
    intent: "The hub Grafana has the plugin, version 7.3.0 with a valid signature, and is running normally."
```
