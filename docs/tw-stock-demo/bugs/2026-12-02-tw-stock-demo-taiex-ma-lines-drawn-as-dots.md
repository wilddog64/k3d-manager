# tw-stock-demo: TAIEX K-line moving averages look dotted; 0050's do not

**Status:** LIVE-VERIFIED — fixed by tw-stock-demo v0.0.9b (`3866f608`), on the hub since 2026-12-02 (deploy/hub `b1f95032`); operator screenshot shows solid TAIEX MA lines
**Priority:** P3 (proposed; cosmetic, data is correct)
**Introduced by:** tw-stock-demo v0.0.8 (`c3c07968`, TAIEX K-line panel 8)
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Triage:** v0.0.9b → `docs/plans/tw-stock-demo-v0.0.9b-ma-lines-no-points.md` (operator, 2026-12-02: "Go for 0.0.10", then "Can we do this at 0.0.9?")
**Branch:** v0.0.9 (follow-up PR to main before the v0.0.9 promote)
**Prior art:** docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-kline-weekend-gaps.md (not scored) — read, different root cause

## What happened

The operator's friend (Taiwan market user), 2026-12-02 08:04: "加權的圖均線為何會一點一點的, 元大50的就不會" (why are the
TAIEX chart's moving averages dot by dot, when 0050's are not).

Hub DB, read-only, 2026-12-02 (`stock-demo-pg-0` via m5-air.local), panel 8's exact query: 200 rows 2026-02-02 to
2026-12-02, 0 weekend rows, ma5 196 / ma20 181 / ma60 141 non-null (nulls only in the first n-1 rows, by design). TAIEX
and 0050 daily moves agree (2026-11-16 −6.03% vs −5.90%; daily stddev 2.23% vs 2.34%); 0 TAIEX rows with inconsistent
OHLC. So the data is complete.

Panels 1 (0050) and 8 (TAIEX) on `main` (`2a50ef50`) differ only in description, unit, and `gridPos` (TAIEX w=24, h=8;
0050 w=16, h=9). Neither sets `custom.showPoints`, so Grafana uses `auto`, which draws points when data is sparse for
the width. Hypothesis (unconfirmed, Claude cannot render the hub Grafana): the wider TAIEX panel crosses the auto
threshold at the 6-month default range, so each MA line shows a point per trading day.

## Fix options (for triage)

1. Set `custom.showPoints: "never"` on the ma5/ma10/ma20/ma60 overrides in panels 1 and 8 (confirm the cause from the
   reporter's screenshot first).

## Cause confirmed (2026-12-02 08:55)

Reporter's screenshot (operator relayed): every MA line (ma5 yellow, ma10 blue, ma20 purple, ma60 orange) carries a
marker on each trading day, between the candles — Grafana's `showPoints: auto` behaviour, as hypothesised. Reporter:
"均線上有一點一點, 可能要改預設值" (the MA lines have dots; the default probably needs changing). Fix option 1 stands.

## Live check (Claude, 2026-12-02 23:26Z, read-only via the operator's m5 pane)

After the operator's `make hub-deploy REF=b1f95032` (deploy/hub `015413c..b1f9503`), ArgoCD `hub-tw-stock-demo` revisions
are `3866f608` (tw-stock-demo v0.0.9b) and `b1f95032`. The deployed ConfigMap `stock-demo/tw-stock-demo-dashboard-v2`
contains 8 `custom.showPoints` → `never` overrides (ma5/ma10/ma20/ma60 in panels 1 and 8), as v0.0.9b specifies. Still
to see: a zoomed screenshot from the operator or the friend showing solid TAIEX MA lines.

**Operator screenshot (2026-12-02, Grafana on the hub, code 0050, last 6 months):** the 均線趨勢 (MA20) table shows 11
rows with Signal cells coloured as specified (偏多 red: 2454; 偏空 green: 2303, 2317, 2881; 整理 gray), values matching
Claude's TREND_SQL run; the 均線趨勢 0050 tile shows 整理 on gray. The stock K-line panel's ma5/ma10/ma20/ma60 are drawn as
solid lines without per-day points. The TAIEX panel (panel 8) is not in this screenshot.

**Operator screenshot 2 (2026-12-02):** the TAIEX 加權指數 panel's ma5/ma10/ma20/ma60 are solid lines with no per-day points over the last 6 months. Closed.
