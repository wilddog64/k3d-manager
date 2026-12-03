# tw-stock-demo: K-line leaves two empty candle slots after every trading week

**Status:** OPEN — triaged into tw-stock-demo v0.0.11 (moved from v0.0.10, 2026-12-03)
**Priority:** P3 (proposed; cosmetic, data is correct)
**Classified:** P3 by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** tw-stock-demo v0.0.1 (`1ab8f65`, first dashboard commit; candlestick panel on a time axis — corrected from v0.0.4 by Fable, verified by Claude)
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-03 (proof done; spec intents to approve)
**Triage:** v0.0.10 → moved to v0.0.11 `docs/plans/tw-stock-demo-v0.0.11-trading-day-axis.md` (operator, 2026-12-02: "Go for 0.0.10"; 2026-12-03: "go ahead to write v0.0.11 spec")
**Branch:** v0.0.11 (not yet cut)
**Prior art:** not run — Pass 1 exact slug: no match in docs/tw-stock-demo/bugs/; Pass 2 `make find-similar-docs` unavailable (login keychain locked)

## What happened

The operator's friend (Taiwan market user), 2026-12-01 17:49: "看K線每四五根就會空白兩根" (every four or five candles there are two
blank ones). Hub DB, read-only, 2026-12-01 (`kubectl -n stock-demo exec stock-demo-pg-0 -- psql`, via m5-air.local):
every code has 199 rows from 2026-02-02 to 2026-12-01 and **0 rows on Saturday or Sunday**. The gaps are not missing data:
panel 1 (`type: candlestick`, `dashboards/tw-stock-demo.json`) places bars on a real time axis, so weekends and market
holidays show as empty slots. Taiwan charting tools draw consecutive trading days with no gaps.

The Volume and Institutional net flows panels (timeseries, bars) share the same axis and show the same gaps.

## Fix options (for triage)

Prove first, on the deployed Grafana version, whether a panel can draw a trading-day (category) axis
(rule: prove external behaviour before dispatch).

1. A panel with a category x-axis (an ECharts-based panel plugin), with the date as the label; needs a plugin install
   on the hub Grafana.
2. Keep the built-in panels and accept the gaps; add a description line.

## Recurrence

2026-12-02 08:04, same reporter: "六日問題還沒解決?" (is the Saturday/Sunday problem still unsolved?). Operator relayed it;
Claude proposed the category-axis plugin route (prove on the deployed Grafana first) for v0.0.10, pending the operator's
decision.

## Reporter again (2026-12-02 15:39, relayed by the operator)

"X軸應該取資料裡的日期才對, 不只是六日, 國定假日也沒資料" — the axis should use the dates present in the data: not
only weekends, national holidays have no data either. So the fix must be a trading-day (category) axis built from the
data's dates, not a weekend skip. Covered by `docs/plans/tw-stock-demo-v0.0.10-kline-trading-day-axis.md`.
