# tw-stock-demo v0.0.4b — run the dashboard's own queries: SQL in real Postgres, PromQL in promtool

**Status:** VERIFIED 2026-12-01 — tw-stock-demo@fb09c12d, offline_tested mark recorded; offline-only scope (no live evidence), shipped in PR #5 merge `9c3d5255`. Was: LANDED — tw-stock-demo@fb09c12d (auto: land 2026-11-30; verify pending); rev 2 (Fable review applied); dispatch after child a lands; intents re-shown before dispatch
**Parent:** [`tw-stock-demo-v0.0.4-taiwan-dashboard.md`](tw-stock-demo-v0.0.4-taiwan-dashboard.md); sibling a (dashboard JSON) has landed on `v0.0.4` before this starts. Everything you need is in this file.
**Approval:** operator 2026-11-30 — "split plan up and dispatch"
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.4` (after a lands)
**Risk:** low (tests only)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-30
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "approved" (rev 2 intents as shown 18:57 PST; rev 1 "intents approve")

## Why

String checks on the dashboard JSON cannot show that its queries return the right rows or the right series. A review
found the first live-tile expression returned the highest value across poller pods instead of the newest; only a real
evaluator catches that.

## Query locations in `dashboards/tw-stock-demo.json` (read them; never copy the query text into the test)

- K-line: the panel with `type == "candlestick"`, `targets[0]["rawSql"]`.
- Volume: the panel with `title == "Volume"`, `targets[0]["rawSql"]`.
- Low annotation: `annotations["list"]` entry with `name == "Low"`, `["target"]["rawSql"]`.
- Picker: `templating["list"]` entry with `name == "code"`, `["query"]`.
- Live tiles: panels titled `"Last price"` and `"Change percent"`, `targets[0]["expr"]`.

## Change 1 — `tests/test_sql.py`, new test `test_dashboard_sql_against_postgres`

- Temp cluster: you may extract the existing inline setup (`tests/test_sql.py:17-28` and `97-103`) into one helper and
  call it from all three tests, keeping the two existing tests' behaviour; skip when `psql`/`pg_ctl`/`initdb` are
  missing and fail under `REQUIRE_PSQL=1`, exactly as `tests/test_sql.py:11-15` does. Create the tables by running
  `sql/schema.sql`.
- Substitution: replace `${code:sqlstring}` with `'2330'`; replace `$__timeFilter(trade_date)` with
  `trade_date BETWEEN '2026-11-03T00:00:00Z' AND '2026-11-30T00:00:00Z'` (what Grafana 12.4.15 emits,
  `macros.go:203`). Assert no `$` remains in any query after substitution. Run with `psql -At -F '|'`; compare numbers
  as `Decimal`.
- Data (insert in the test): `daily_bar` for `2330`, 12 trading days `2026-11-03` … `2026-11-18` (skip weekends) with
  closes `100, 102, 101, 103, 105, 104, 106, 108, 107, 109, 111, 110`; day 3 is a down day (`open > close`), day 5 is
  flat (`open == close`), the rest up (`open < close`); lows distinct, the lowest `95` on `2026-11-06`. One extra
  `2330` row on `2026-10-20` (outside the range) with low `80`. A `daily_bar` row for code `2317` with low `50` inside
  the range. Volumes distinct per row. `ticker`: `('2330','台積電','tse')`, `('0050','0050','tse')`.
- Assertions:
  - K-line (2330 rows only, 13 rows incl. 2026-10-20, ordered by time): `ma5` on the 5th and 6th rows equal the mean
    of their own preceding five closes (shows the window slides); `ma10` on the 10th and 11th rows likewise; no row
    from `2317`.
  - Volume: the down day's volume is in `down_volume` with `up_volume` null; the flat day's in `up_volume`; every other
    row in `up_volume`.
  - Annotation: exactly one row, `2026-11-06`, text `Low 95…` (starts with `Low 95`) — not the 2026-10-20 row and not
    the `2317` row.
  - Picker: rows exactly `[("0050", "0050"), ("2330 台積電", "2330")]`.

## Change 2 — new `tests/test_promql.py`

- Skip when `promtool` is not on PATH (`pytest.skip("promtool not installed")`).
- Build a promtool unit-test YAML in `tmp_path` from the dashboard's Last price and Change percent expressions with
  `$code` replaced by `0050`, then run `promtool test rules <file>` and assert exit 0 (print its output on failure).
  No `rule_files` needed. `evaluation_interval: 1m`, `interval: 1m`.
- Scenarios (each for both metrics `tw_stock_last_price` and `tw_stock_change_percent`, labels `code`, `pod`):
  1. **Rollout, price fell:** pod `old` value `100` (change `2`) for 10 min then `stale`; pod `new` absent 12 min then
     `95` (change `-3`) for 60 min; eval at 60m → exactly `{code="0050"} 95` (and `-3`).
  2. **Restart while closed:** pod `a` `100` for 10 min then stale; pod `b` absent 12 min, `95` for 10 min, then stale;
     eval at 120m → `{code="0050"} 95`.
  3. **Single live pod (control):** one pod `98.85` for 30 min; eval at 30m → `98.85`.
- Positive control in the same file: the same scenario 1 run against
  `max by (code) (last_over_time(tw_stock_last_price{code="0050"}[3d]))` must make `promtool` exit non-zero.
- Capture comment at the top: promtool 3.1.0, m4, 2026-11-30 (scenario shapes reproduced from the review run).

## What NOT to Do

- Touch only `tests/test_sql.py` and `tests/test_promql.py`. Do not edit the dashboard, docs, `stockdemo/`, `sql/`.
- Do not hard-code dashboard query text in the tests; read it from the JSON. No network.

## Files

| File | Change |
|---|---|
| `tests/test_sql.py` | edit (new test; optional shared temp-cluster helper) |
| `tests/test_promql.py` | new |

## Acceptance

```yaml
must:
  - id: V4B-M1
    text: the dashboard's SQL, run in real Postgres, gives sliding MAs, volume split by direction, one Low row inside the range for the selected code, and "2330 台積電" in the picker
  - id: V4B-M2
    text: the live-tile expressions, run in promtool, return the newest pod's value after a rollout and after a restart while closed
must_not:
  - id: V4B-N1
    text: a live-tile expression that returns the highest value instead of the newest passes the tests
  - id: V4B-N2
    text: the annotation picks a row outside the time range or from another code and the tests pass
evidence:
  - id: V4B-E1
    proves: [V4B-M1, V4B-N2]
    kind: offline
    command: make test-sql (Claude, docker on m4) and make test
    intent: >-
      The dashboard's actual queries run on a real database and give the right moving averages, volume colors,
      low-point day and Chinese picker labels.
  - id: V4B-E2
    proves: [V4B-M2, V4B-N1]
    kind: offline
    command: python3 -m pytest -q tests/test_promql.py with promtool 3.1.0 on PATH (Claude on m4); mutant — set panel 4's expr to plain max by (code) last_over_time and the test fails
    intent: >-
      After a poller restart the price tile's query picks the newest price, not the higher old one, checked with
      Prometheus's own test tool.
interface:
  - tests/test_promql.py
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason; `test_promql.py` may skip in the sandbox),
`make lint` clean. The worktree `.git` is read-only: do not commit; list the changed files in your last message.
