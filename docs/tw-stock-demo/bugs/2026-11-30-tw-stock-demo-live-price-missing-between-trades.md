# tw-stock-demo: live last price and change percent vanish between trades (MIS z = "-")

**Status:** LIVE-VERIFIED — tw-stock-demo v0.0.3 (`880c079`, PR #4 merged `4f458f5`), hub 2026-11-30 18:35 PST
**Priority:** P1 (live price panels of the just-deployed v0.0.2 show No data; no workaround)
**Introduced by:** tw-stock-demo M1 (`tsd-m1-app`, `stockdemo/parse.py` `parse_mis`, `stockdemo/live.py` `poll_once`)
**Should have been caught by:** offline test (the MIS fixture was captured after the close, when `z` always holds a price)
**Introducing change reviewed:** yes (Argon, PR #1)
**Prior art:** not run (Pass 1 exact slug: no match; Pass 2 unavailable, embeddings credential not readable from this session)
**Fix spec:** `docs/plans/tw-stock-demo-v0.0.3-live-price-between-trades.md` (tw-stock-demo repository, `docs/plans/tw-stock-demo-v0.0.3-live-price-between-trades.md`)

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

## Verification

Hub, 2026-11-30 18:35 PST (market open), app `hub-tw-stock-demo` Healthy on revision `880c079`: hub Prometheus
returns 5 series each for `tw_stock_last_price` (0050 98.85, 2317 227.00, 2330 2315.00, 2454 4130.00, 6488 618.00) and
`tw_stock_change_percent` (6488 +9.96%, near the daily limit); `tw_stock_poll_errors_total 0`. Offline: make test
25 passed / 2 skipped, mutants killed (v0.0.3 a-d, v0.0.3a a-c).
