# tw-stock-demo: fixes from the PR #1 Argon review (backfill load fails, flows, TPEx trades, hardening)

**Status:** LANDED — tw-stock-demo `0410fa5` (v0.0.1), 2026-11-30
**Priority:** P1 (blocks PR #1: the backfill Job cannot load)
**Introduced by:** tw-stock-demo M1 (`tsd-m1-app`, `1ab8f65`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Argon)
**Waiting on:** live check — since 2026-11-30 (M2 deploy)
**Prior art:** `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-ticker-name-is-the-code.md` (n/a) — folded in here
**Detected by:** blind Argon review `tsd-pr1-review-argon` (brief `docs/plans/review-tw-stock-demo-v0.0.1-pr1.md`), NEEDS FIXES; findings 1–3 confirmed by Claude against the code and fixtures
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.1` (head `1ab8f65`)
**Implementer:** Luna (codex). **Verifier:** Claude, from `## Acceptance` only.
**Intent approved:** operator, 2026-11-30
**Intent approval words:** "Approved" (TSD-F-E1..E3 as shown)

## Problems (all confirmed)

1. **Backfill Job always fails to load (blocker).** `stockdemo/export.py:76` `backfill()` writes only `bars.csv` and
   `tickers.csv`; `sql/load.sql` lines 5 and 8 `\copy` `valuation.csv` and `flows.csv` with `ON_ERROR_STOP=1`.
2. **Foreign net misses foreign dealers.** `stockdemo/parse.py:67` `parse_t86` uses `r[4]` (外陸資買賣超股數(不含外資自營商))
   for `foreign_net`; the TWSE total `r[18]` equals `r[4] + r[7] + r[10] + r[11]` (`r[7]` 外資自營商買賣超股數). The
   fixture has `r[7] = 0` for all rows, so T4's numbers stay the same.
3. **TPEx trades hard-coded 0.** `stockdemo/parse.py:76` passes `0`; the fixture has `TransactionNumber` (`12275` for 6488).
4. **Ticker name is the code** (the P3 doc above). `export.py:29` `_ticker_rows()` writes `name=code`.
5. **Hardening.** `config.py` accepts any code string; `live.py:36` writes label values unescaped; the dashboard SQL uses
   `'$code'`; `parse.number()` accepts `NaN`/`Infinity`; `parse_mis` parses `tlong` with bare `Decimal()` (raises on
   `""`/`-`); Postgres mounts the PVC root as `PGDATA` (fails where the volume has `lost+found`).

## Change

| # | File | Change |
|---|---|---|
| 1 | `stockdemo/export.py` | `backfill()` also writes header-only `valuation.csv` and `flows.csv` |
| 2 | `stockdemo/parse.py` | `parse_t86`: `foreign_net = r[4] + r[7]` (each through `number()`, `None` → 0) |
| 3 | `stockdemo/parse.py` | `parse_tpex`: `trades` from `r.get("TransactionNumber")` |
| 4 | `stockdemo/export.py`, `sql/load.sql` | `daily()` names come from `STOCK_DAY_ALL` `Name` and TPEx `CompanyName` (trimmed), falling back to the code; `backfill()` writes the code as the name; the `ticker` upsert in `load.sql` keeps the existing name when the new name equals the code: `SET name = CASE WHEN EXCLUDED.name = EXCLUDED.code THEN ticker.name ELSE EXCLUDED.name END` |
| 5a | `stockdemo/config.py` | accept a code only if `code.isalnum()` (others ignored) |
| 5b | `stockdemo/live.py` | escape `\`, `"` and newline in label values |
| 5c | `dashboards/tw-stock-demo.json` | every `'$code'` → `${code:sqlstring}` (Grafana adds the quotes) |
| 5d | `stockdemo/parse.py` | `number()` returns `None` for a non-finite Decimal; `parse_mis` timestamp via `number(tlong)`, `None` if missing or ≤ 0 (and then no timestamp sample) |
| 5e | `deploy/postgres.yaml` | env `PGDATA=/var/lib/postgresql/data/pgdata` |

## Tests (add to the existing files; `tests/fixtures/` read-only)

| ID | Test |
|---|---|
| F1 | `backfill()` with stubbed sources writes all four CSVs, `valuation.csv` and `flows.csv` header-only; and `test_sql.py` (when psql exists) loads a backfill-shaped directory without error |
| F2 | `parse_t86` on a synthetic row with `r[7] = 1000` → `foreign_net` = `r[4] + 1000`; the fixture's 0050 values unchanged (`11484011, 2150000, -2763984, 10870027`) |
| F3 | `parse_tpex` fixture → 6488 `trades == 12275` |
| F4 | `daily()` → `tickers.csv` 2330 name equals the fixture's trimmed `Name`; 6488 equals TPEx `CompanyName`; `test_sql.py` (when psql exists): load daily then backfill-shaped tickers → name kept |
| F5 | `STOCKDEMO_TICKERS='2330:tse,a"b:tse,6488:otc'` → codes `2330`, `6488`; `metrics()` with a value whose code contains `"` (set on `poller.values` and a patched `tickers`) → escaped `\"` in the label; `number("NaN")`, `number("Infinity")`, `number("X0.00")` → `None`; MIS row with `tlong: ""` parses with no timestamp sample; `Poller(interval=1).base == 5` |
| F6 | `test_assets`: dashboard has no `'$code'` and uses `${code:sqlstring}`; Postgres container env has `PGDATA` under the mount; every pod has `automountServiceAccountToken: false` |

## What NOT to Do

- No new dependencies; no network in tests; do not edit `tests/fixtures/`.
- Do not change metric names, table names, CSV headers or the Secret contract.
- Do not touch the live poller's trading-hours gate, backoff or the backfill sleep.

## Files

| File | Change |
|---|---|
| `stockdemo/export.py` | edit |
| `stockdemo/parse.py` | edit |
| `stockdemo/config.py` | edit |
| `stockdemo/live.py` | edit |
| `sql/load.sql` | edit |
| `dashboards/tw-stock-demo.json` | edit |
| `deploy/postgres.yaml` | edit |
| `tests/test_export.py` | edit |
| `tests/test_parse.py` | edit |
| `tests/test_live.py` | edit |
| `tests/test_assets.py` | edit |
| `tests/test_sql.py` | edit |

## Acceptance

```yaml
must:
  - id: TSD-F-M1
    text: the backfill output loads with sql/load.sql (all four CSVs present)
  - id: TSD-F-M2
    text: foreign_net includes foreign dealers; TPEx trades come from TransactionNumber; ticker names are real and survive a backfill
  - id: TSD-F-M3
    text: ticker codes are alphanumeric, metric labels are escaped, the dashboard quotes $code with sqlstring, non-finite or missing numbers become None, PGDATA is a subdirectory
must_not:
  - id: TSD-F-N1
    text: backfill output missing valuation.csv or flows.csv
  - id: TSD-F-N2
    text: foreign_net that ignores r[7]
  - id: TSD-F-N3
    text: a backfill load overwriting a real ticker name with the code
evidence:
  - id: TSD-F-E1
    proves: [TSD-F-M1, TSD-F-M2, TSD-F-M3, TSD-F-N1, TSD-F-N2, TSD-F-N3]
    kind: offline
    command: make test && make lint
    intent: >-
      The backfill job's files load cleanly, the foreign-investor flow adds up to the exchange's total, the over-the-counter
      stock shows its real trade count and company names stay real after a backfill, and the input-checking fixes hold.
  - id: TSD-F-E2
    proves: [TSD-F-M1, TSD-F-N3]
    kind: offline
    command: Claude loads a daily export then a backfill export twice into the pinned postgres:17-alpine and checks rows and names
    intent: >-
      I load real exporter output into the same Postgres the cluster will run, to prove the backfill no longer fails and
      does not wipe the company names.
  - id: TSD-F-E3
    proves: [TSD-F-N1, TSD-F-N2, TSD-F-N3]
    kind: offline
    command: Claude mutants (a) drop the two header-only writes, (b) foreign_net = r[4] only, (c) ticker upsert always takes the new name
    intent: >-
      I undo each fix on purpose and confirm a test catches it.
interface:
  - python3 -m stockdemo.export daily|backfill --out DIR [--months N]
```

## Worker definition of done

`make test` green (report pass/skip counts and each skip reason), `make lint` clean. The worktree `.git` is read-only:
do not commit; list the changed files in your last message.
