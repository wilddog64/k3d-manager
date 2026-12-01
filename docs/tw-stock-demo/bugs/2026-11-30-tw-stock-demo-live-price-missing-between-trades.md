# tw-stock-demo: live last price and change percent vanish between trades (MIS z = "-")

**Status:** OPEN — fix spec written, dispatch pending
**Priority:** P1 (live price panels of the just-deployed v0.0.2 show No data; no workaround)
**Introduced by:** tw-stock-demo M1 (`tsd-m1-app`, `stockdemo/parse.py` `parse_mis`, `stockdemo/live.py` `poll_once`)
**Should have been caught by:** offline test (the MIS fixture was captured after the close, when `z` always holds a price)
**Introducing change reviewed:** yes (Argon, PR #1)
**Waiting on:** dispatch — since 2026-11-30
**Prior art:** not run (Pass 1 exact slug: no match; Pass 2 unavailable, embeddings credential not readable from this session)
**Fix spec:** [`docs/plans/tw-stock-demo-v0.0.3-live-price-between-trades.md`](../../plans/tw-stock-demo-v0.0.3-live-price-between-trades.md)

## What happened

Found 2026-11-30 17:45 PST during the v0.0.2 hub live check (operator screenshot: "Last price" and "Change percent"
panels show No data; K-line from Postgres works).

- Hub Prometheus (read-only query, 2026-11-30 17:45 PST): `tw_stock_last_price{code="0050"}` and
  `tw_stock_change_percent{code="0050"}` return 0 series; `tw_stock_market_open` returns `1`.
- Poller `/metrics` (read-only exec into `deploy/stock-demo-live`): `tw_stock_prev_close` and
  `tw_stock_quote_timestamp_seconds` present for every code, no `tw_stock_last_price` line.
- Public MIS API probe from m4, 2026-12-01T01:47:12Z (09:47 Taipei, market open), all five configured stocks:
  `z` = `"-"` for every row while `b` (bids) and `a` (asks) hold prices, e.g. 2330 `y=2280.0000 b=2305.0000_… a=2310.0000_…`.
  Saved as `scratchpad/twse_mis_20261201_intraday.json`, to become the test fixture.

Cause: MIS sets `z` only on the snapshot of a trade; between trades it is `"-"`. `parse_mis` maps that to
`last_price=None` (and so `change_percent=None`), `Poller.poll_once` replaces each stock's values wholesale, and
`metrics()` skips `None` values, so both series are absent most of the session. The M1 fixture
`tests/fixtures/twse_mis_20261130.json` was captured after the close, so the offline tests never saw `"-"`.
