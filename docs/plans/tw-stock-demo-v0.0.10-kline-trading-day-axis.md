# tw-stock-demo v0.0.10 — K-line on a trading-day axis (no weekend and holiday gaps)

**Status:** SUPERSEDED — 2026-12-03 by `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (proof done there; moved to v0.0.11)
**Approval:** operator, 2026-12-02 — "Go for 0.0.10"
**Bug:** [`2026-12-01-tw-stock-demo-kline-weekend-gaps.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-kline-weekend-gaps.md) (reporter asked again 2026-12-02)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.10` (not yet cut); likely also k3d-manager Grafana values (plugin install)
**Filed:** 2026-12-02

## Why

The built-in candlestick panel uses a calendar time axis, so weekends and holidays show as blank slots ("每四五根就會空白
兩根"). Taiwan charting tools draw trading days back to back.

## Baseline (read-only, hub, 2026-12-02 17:01Z)

`monitoring/kube-prometheus-stack-grafana`: `grafana/grafana:12.4.15` (digest-pinned); no `GF_INSTALL_PLUGINS`, so no
panel plugins beyond the built-ins.

## Proof before the spec (rule: prove external behaviour before dispatch)

1. On Grafana 12.4.15, find a panel that draws candles on a category (trading-day) axis: a signed ECharts-based panel
   plugin, at a pinned version, with its licence and signature status.
2. Prove it on a scratch Grafana 12.4.15 (local container, not the hub): candles, MA lines, volume, and the PostgreSQL
   datasource, from a copy of the panel SQL.
3. Decide the install path on the hub (Helm values `plugins:` pinned version, or a sidecar) — the hub change is run or
   approved by the operator.

## Scope (to be specified after the proof)

Panels 1 and 8 (and the volume / turnover panels sharing their axis) move to the proven panel type; fallback if no
plugin qualifies: keep the built-in panels and state the gaps in the panel descriptions.
