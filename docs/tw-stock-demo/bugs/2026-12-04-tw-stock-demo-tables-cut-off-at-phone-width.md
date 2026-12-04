# tw-stock-demo: three tables cut off columns on a phone (Valuation, 均線趨勢 (MA20), 近10個交易日)

**Status:** OPEN — captured 2026-12-04; fix spec rev 2 (v0.0.17), intents await approval
**Priority:** P3 (proposed; cosmetic, the columns are reachable by a sideways swipe inside the table)
**Classified:** P2 by Neon (gemini-4-neon-high, blind, from the doc alone), P3 by Fable (blind), 2026-12-04 — P2 stands until the operator decides
**Introduced by:** pre-existing (Grafana 12.4.15 TableNG column floor; every table since v0.0.4 with no width settings)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04
**Triage:** patch → tw-stock-demo v0.0.17 (operator, 2026-12-04: "Yes, and have fable/neon reviewed then send me intents")
**Branch:** tw-stock-demo `v0.0.17`
**Prior art:** `docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-valuation-pb-column-cut-off.md` (exact-slug pass 2 unavailable: login keychain locked, no embeddings credential) — read; same root cause for the Valuation table, folded into this bug
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.17-phone-width-tables.md`

## What happened

Operator phone screenshots, 2026-12-04 11:52–11:53 (iPhone, 402 px CSS width), of the main dashboard
(`tw-stock-demo`) and Claude's v0.0.16 live check of the TAIEX share (`tw-stock-taiex`, public share
`12847518b7724206a8dd1c1996258606`), hub Grafana 12.4.15:

- Main dashboard **Valuation** (panel 3, 5 columns) shows Code and Date; P/E, Dividend yield and P/B are off screen.
- Main dashboard **均線趨勢 (MA20)** (panel 10, 7 columns) shows Code and Date; the other five are off screen.
- TAIEX share **近10個交易日** (panel 4, 6 columns): the third column runs off the right edge.

## Cause

Grafana 12.4.15 TableNG `computeColWidths` (`packages/grafana-ui/src/components/Table/TableNG/utils.ts:925`, tag
`v12.4.15`) gives every column without `custom.width` the width `max(custom.minWidth ?? 150, share)`. None of the three
tables sets a width, so each needs at least columns × 150 px (750, 1050, 900) inside a 352 px phone table. v0.0.16 fixed
the same thing for TAIEX panel 5 (`minWidth 50` + `wrapText`).

## Fix options (for triage)

Operator chose, 2026-12-04: wrap + trim columns; dates shown as MM/DD; the two wide tables freeze their first column
and keep every column (a short sideways swipe). Details in the fix spec.
