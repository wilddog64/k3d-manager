# tw-stock-demo: the live writer saves KGI's 13:30:00 tick as the day's close, not the official closing-auction close

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies) — wrong saved close, no viewer sees it yet; blocks child K
**Introduced by:** tw-stock-demo `e1dafcf7` (v0.0.21 child J, index live writer); kept by `960e1d5c` (PC fix)
**Should have been caught by:** spec (child J assumed KGI's 13:30:00 tick is the close; Fable flagged it as unproven in the PC fix review)
**Introducing change reviewed:** yes (both)
**Waiting on:** operator decision — since 2026-12-17
**Prior art:** `docs/bugs/2026-12-14-tw-stock-live-writer-refuses-the-exchange-page-after-close.md` (identifier grep, pass 2) — read, different root cause (that bug: the writer refused the exchange page after the close; its "Open after review" item is this question, now answered); similarity pass 3 (hub job 5ecf202e): same doc top at 0.767, no other bug doc

## What happened

On kgi-vm, 2026-12-17 09:13 Taipei, the operator ran a read-only query in `stock-demo-pg-0`
(`psql -U stockdemo -d stockdemo`, two `SELECT`s on `index_live` and `index_live_status`):

| 2026-12-16 | open | high | low | close | close time | coverage |
|---|---|---|---|---|---|---|
| `index_live` (our writer) | 35875.92 | 36947.41 | 34847.88 | **36873.06** | 13:30:00 | `full` |
| Exchange page `t 13:33:00` (read by Claude from m4, 2026-12-16 13:38:34 Taipei) | 35875.92 | 36947.41 | 34847.88 | **36866.52** (`z`) | — | — |
| Demo Grafana daily table, row 12/16 (operator screenshot, 2026-12-17) | | | | **36866.52** | | |

Open, high and low match; the close is 6.54 points off, and the row is marked `full`, so nothing flags it.
The writer keeps its own last KGI tick when the feed covers the session (`stockdemo/index_live.py:413-429`; `CLOSE` =
13:30:00 at `:22`) and uses the page only to fill a short feed (`:422`). KGI's 13:30:00 tick is the last continuous
trade value; the official close is the closing-auction result the exchange publishes on the 13:33:00 page (see the page
table in the PC bug doc: `z` changes from 36141.54 on the 13:30:00 page to the close 36102.06 on the 13:33:00 page,
2026-12-15).

- Fails child J's live acceptance IL-E2 ("compare our saved day with the exchange's official numbers") for 2026-12-16.
- Today's row is live and fresh, which proves child I's KC-E3: 2026-12-17 last 38066.21 at 09:12:45, status `live`,
  `updated_at` 01:12:49Z.

**Impact now:** none visible. No panel reads `index_live` yet (child J spec, line 100: reader is child K's dashboard), and
`index_live_display` (`sql/index_live.sql:34`) reports `closed` once `index_bar` has the date. **After child K:** the
day's candle would show the wrong close from 13:30 until the daily job loads the official bar. **Child K should not be
dispatched on top of this.**

## Fix options (for triage)

1. After 13:30, read the exchange page until a page timed after 13:30:00 appears (the 13:33:00 page), and always take its
   `z` as `last` (coverage `filled` when it differs from the KGI tick). The PC fix already parses that page.
2. Keep the KGI tick but mark the day provisional until the official bar arrives, and have K draw the official bar only.
3. Record KGI's ticks between 13:25 and 13:35 on one live day first, to see whether KGI sends the auction close at all
   (Fable's suggestion).
