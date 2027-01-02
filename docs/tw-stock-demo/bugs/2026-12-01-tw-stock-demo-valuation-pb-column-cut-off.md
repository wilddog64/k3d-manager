# tw-stock-demo: Valuation table cuts off the P/B column at normal browser widths

**Status:** LANDED — tw-stock-demo v0.0.17 `bd631a0`. Closed 2026-12-30: repaired with the phone-width bug, which is LIVE-VERIFIED
**Priority:** P3 (proposed; cosmetic, the value is reachable by scrolling or widening the browser)
**Classified:** P3 by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** pre-existing (panel 3 `gridPos.w: 8` since v0.0.4; v0.0.7 shortened the headers but kept the width)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Folded into:** `docs/tw-stock-demo/bugs/2026-12-04-tw-stock-demo-tables-cut-off-at-phone-width.md` (same root cause, all three tables; fix spec v0.0.17), 2026-12-04
**Prior art:** not run — Pass 1 exact slug: no match; Pass 2 `make find-similar-docs` unavailable (login keychain locked in the Claude session, no embeddings credential)

## Symptom

Operator screenshots of `https://grafana.3ai-talk.org/d/tw-stock-demo` on 2026-12-01 (v0.0.6 and v0.0.7 live checks): the
Valuation table shows `Code | Date | P/E | Dividend yield` and the fifth column, `P/B`, is cut off at the panel's right
edge. Spec `docs/plans/tw-stock-demo-v0.0.7-valuation-headers.md` OQ1 predicted this and left the layout unchanged.

## Likely cause

`dashboards/tw-stock-demo.json` panel 3 `gridPos` is `{"x": 0, "y": 13, "w": 8, "h": 8}` (8 of 24 grid columns) for five
columns, one of them `code name` text such as `2330 台積電`.

## Possible fixes (for triage)

1. Widen panel 3 (for example `w: 10`) and shift or narrow the stat tiles to its right (Last price, Change percent,
   Market open) so the row still sums to 24.
2. Set column widths with field overrides (`custom.width`) so all five fit in 8 columns.
3. Leave it (cosmetic).
