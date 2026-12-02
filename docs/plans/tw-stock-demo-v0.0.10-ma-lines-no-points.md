# tw-stock-demo v0.0.10 — K-line moving averages drawn as lines, not dots

**Status:** DRAFT — placeholder; spec, intent lines and Acceptance written when v0.0.10 starts
**Approval:** operator, 2026-12-02 — "Go for 0.0.10"
**Bug:** [`2026-12-02-tw-stock-demo-taiex-ma-lines-drawn-as-dots.md`](../tw-stock-demo/bugs/2026-12-02-tw-stock-demo-taiex-ma-lines-drawn-as-dots.md)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.10` (not yet cut)
**Filed:** 2026-12-02

## Why

The reporter sees the TAIEX K-line's MA lines "一點一點" (dot by dot), not 0050's. Data is complete (bug doc). Hypothesis:
neither panel sets `custom.showPoints`, Grafana 12.4.15's `auto` draws points when data is sparse for the width, and
panel 8 is wider (w=24 vs 16).

## Gate before the spec

**Met 2026-12-02 08:55:** the reporter's screenshot shows a marker on every trading day on all four MA lines (bug doc, "Cause confirmed").

## Scope (to be specified)

- `custom.showPoints: "never"` on the ma5/ma10/ma20/ma60 overrides in panels 1 and 8; test in `tests/test_assets.py`.
