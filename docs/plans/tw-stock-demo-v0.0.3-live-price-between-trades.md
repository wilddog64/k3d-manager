# tw-stock-demo v0.0.3 — live price between trades (MIS z = "-")

**Status:** LIVE-VERIFIED — tw-stock-demo@69d94433 + child v0.0.3a @880c079; tag v0.0.3; PR #4 merged 4f458f5; hub 2026-11-30 18:35 PST; intents approved; rev 2 applies Fable blind review (NEEDS FIXES: 1 blocker, 5 should-fix, 2 nits, all taken)
**Tracked:** tw-stock-demo (OOB repo), P1 bug fix; bug [`docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-live-price-missing-between-trades.md`](../tw-stock-demo/bugs/2026-11-30-tw-stock-demo-live-price-missing-between-trades.md)
**Approval:** operator 2026-11-30 — "can you fix the bug then release?"
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.3` (cut from `main` `f4076e7`; head `3013428` carries the intraday fixture)
**Risk:** low (poller parsing only; no schema, manifest or cluster change)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Approved" (V3-E1, V3-E2, V3-E3 as shown)

## Why

During market hours the TWSE MIS feed returns `z` (last trade price) as `"-"` on every snapshot that is not a trade.
Proof, public MIS API, 2026-12-01T01:47:12Z (09:47 Taipei): all five configured stocks had `z="-"` with numeric
`b`/`a` (best bids/asks, `_`-separated, best first) and `y` (previous close). `parse_mis` turns `"-"` into
`last_price=None`, `Poller.poll_once` overwrites each stock's dict, and `metrics()` omits `None`, so
`tw_stock_last_price` and `tw_stock_change_percent` are missing most of the session (hub Prometheus: 0 series).

## Change

1. `stockdemo/parse.py` `parse_mis`: `last_price` is, in order:
   - `z` when it is a number;
   - otherwise the midpoint `(best_bid + best_ask) / 2` when both the first `_`-separated entry of `b` and of `a` are
     numbers greater than zero (a missing `b`/`a` key counts as not a number);
   - otherwise the one side that is a number greater than zero (limit-up lock: asks empty, bid at the limit;
     limit-down: the reverse);
   - otherwise `None`.
   `change_percent` is computed from that `last_price` and `y` as today. Add `price_source` to each row: `"trade"`,
   `"mid"`, `"bid"`, `"ask"` or `None`. Keep values as `Decimal`. Do not change `prev_close`, `timestamp` or the
   existing `number()` helper.
2. `stockdemo/live.py` `Poller.poll_once`: merge per stock instead of replacing. When the new row's `last_price` is
   `None` and a previous row for that code has a `last_price`, keep the previous `last_price`, set `price_source` to
   `"kept"`, and recompute `change_percent` from it and the new `prev_close`. Other fields take the new row's values.
   Read previous rows with `.get` (existing tests seed partial dicts, `tests/test_live.py:21,38`). Within one snapshot
   the order is trade → mid → one side → kept; a later snapshot's own price always replaces a kept one.
3. `stockdemo/live.py` `metrics()`: unchanged output names; no new metric.
4. `tests/fixtures/twse_mis_20261201_intraday.json`: the captured intraday response (Claude supplies the file in the
   worktree before dispatch); add its row to `tests/fixtures/README.md` (URL, captured 2026-12-01T01:47:12Z, host m4,
   market open, every `z` is `"-"`).
5. Tests (`tests/test_parse.py`, `tests/test_live.py`):
   - intraday fixture: every configured code gets `price_source == "mid"`, a numeric `change_percent`, and a
     `last_price` equal to a hard-coded expected midpoint (2330 → `Decimal("2307.5")`, and so on from the fixture);
   - an explicit row with numeric `z` and numeric `b`/`a` whose midpoint differs from `z` yields `last_price == z`;
   - limit lock: `z="-"`, numeric `b`, `a="-"` yields the bid with `price_source == "bid"` (and the mirror for ask);
   - a row with `z="-"` and no `b`/`a` keys yields `None`;
   - the existing after-close fixture still yields `last_price == z` and `price_source == "trade"`;
   - replace the assertion at `tests/test_parse.py:44` (`z="-"` gives `None`): with `z="-"` and numeric `b`/`a` the
     result is the midpoint; with `z="-"`, `a="-"` the result is `None`;
   - poller: a first poll with a trade price, then a poll where that stock has `z="-"` and neither `b` nor `a` usable,
     keeps the first price with `price_source == "kept"` and recomputes `change_percent` against the new `y`;
     `metrics()` then contains `tw_stock_last_price` and `tw_stock_change_percent` for that code. Every poller test
     asserts `poll_once()` returned `True` and `errors == 0` (it swallows exceptions, `live.py:24`);
   - poller positive control: a later poll with a new numeric `z` replaces the kept price.
6. `CHANGELOG.md`: change `## v0.0.2 (unreleased)` to `## v0.0.2 (2026-11-30)`; add a v0.0.3 entry, one line.
7. Docs that state the old rule (operator approved the midpoint on 2026-11-30, overriding M1's "never report `pz`"):
   - `docs/architecture.md:56`: between trades the poller reports the bid/ask midpoint, else one side, else keeps the
     last price;
   - `docs/data-model.md:36,38`: `tw_stock_last_price` is the last trade price, or between trades the midpoint (or one
     side at a limit lock), or the last known price; change percent follows it;
   - `docs/data-sources.md:26`: `z` is `-` on every snapshot that is not a trade (not only before the first trade);
     `b`/`a` are `_`-separated best bids/asks, best first;
   - `docs/operations.md:61`: drop "no trade yet today" as a cause unless there is also no bid or ask;
   - `docs/development.md:13,35`: replace "never report `pz` as the last price" with the trade → mid → one side →
     kept order; `pz` itself stays unused.

## What NOT to Do

- Do not change the metric names, the dashboard, manifests, SQL, the poll interval or market-hours logic.
- Do not edit `tests/fixtures/twse_mis_20261130.json`. No network calls in tests.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | edit |
| `stockdemo/live.py` | edit |
| `tests/test_parse.py` | edit |
| `tests/test_live.py` | edit |
| `tests/fixtures/twse_mis_20261201_intraday.json` | new (supplied by Claude) |
| `tests/fixtures/README.md` | edit |
| `CHANGELOG.md` | edit |
| `docs/architecture.md` | edit |
| `docs/data-model.md` | edit |
| `docs/data-sources.md` | edit |
| `docs/operations.md` | edit |
| `docs/development.md` | edit |

## Contract readers

`tw_stock_last_price` / `tw_stock_change_percent` are read by the dashboard panels "Last price" and
"Change percent" (`dashboards/tw-stock-demo.json`, Prometheus uid `prometheus`); names and labels are unchanged.
`parse_mis` is called only by `stockdemo/live.py` (`grep -rn parse_mis stockdemo`). M2b's ApplicationSet pins the
tw-stock-demo commit (`scripts/etc/argocd/applicationsets/tw-stock-demo.yaml:30` in k3d-manager); Claude bumps that
SHA after this lands and merges.

## Acceptance

```yaml
must:
  - id: V3-M1
    text: during market hours every configured stock exports tw_stock_last_price and tw_stock_change_percent, from the last trade or else the bid/ask midpoint
  - id: V3-M2
    text: within one snapshot a real trade price wins over the midpoint, one side or a kept price
must_not:
  - id: V3-N1
    text: a snapshot with z "-" and numeric bid/ask leaves that stock without tw_stock_last_price
  - id: V3-N2
    text: a snapshot with z "-" and no usable bid/ask erases a price the poller already had
evidence:
  - id: V3-E1
    proves: [V3-M1, V3-M2, V3-N1, V3-N2]
    kind: offline
    command: make test && make lint (worker and Claude, outside the sandbox)
    intent: >-
      Using a real snapshot taken while the market was open, every stock gets a live price and a percent change, and a
      real trade price is still preferred when there is one.
  - id: V3-E2
    proves: [V3-N1, V3-N2]
    kind: offline
    command: Claude mutants (a) drop the midpoint fallback, (b) replace instead of merge in poll_once, (c) prefer the midpoint over z, (d) drop the one-side fallback; each must fail make test
    intent: >-
      I break each rule on purpose and confirm a test catches it.
  - id: V3-E3
    proves: [V3-M1]
    kind: live
    command: after the hub promote, read-only Prometheus query on the hub during market hours (Claude)
    intent: >-
      On the live dashboard, Last price and Change percent show numbers for every stock while the market is open.
interface:
  - python -m stockdemo.live
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. The worktree `.git` is read-only:
do not commit; list the changed files in your last message.
