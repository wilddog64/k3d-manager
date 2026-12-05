# tw-stock-demo v0.0.9 — TAIEX parsers keep a month's good rows when one row is unreadable

**Status:** LANDED — tw-stock-demo@61959570 (auto: land 2026-12-02; verify pending); Fable (APPROVE WITH NITS) and Neon (NEEDS FIXES) blind reviews applied; intents E1 (reworded) and E2 approved by the operator 2026-12-02
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "Approved" (rev 2 E1 and E2 as shown, after the intent lines were agreed)
**Source:** [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md) (Neon PR #9 review finding 4)
**Approval:** operator, 2026-12-01 — "so we do (b) and fix P3 at v0.0.9?"; 2026-12-02 — "write spec for second. Be sure to have fable and neon review"
**Project / version:** OOB `tw-stock-demo`, `v0.0.9` (second change of the release, beside `tw-stock-demo-v0.0.9-ma20-trend.md`)
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.9` (`c3c07968`, the v0.0.8 merge), landed onto `v0.0.9`
**Risk:** low. Two pure parser functions and their test; no SQL, dashboard, deploy or loader change.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02
Everything the worker needs is in this file.

## Intent lines (operator, 2026-12-02)

Drafted by Claude, corrected by the operator: line 1 after the operator asked "Users have to login Grafana to view
dashboard right?" (confirmed live: `/d/tw-stock-demo` → 302 to `/login`, API 401 without credentials); lines 2 and 3:
"I have no issues with 2 and 3".

1. **For:** the operator and the people given a hub Grafana login, plus anyone shown screenshots.
2. **Must never:** silently lose a whole month of the index because of one odd TWSE row, or hide that TWSE changed its
   format entirely.
3. **Done when:** a glitchy month still shows its other days, and a fully unreadable month shows up in the log.

## Why

`stockdemo/parse.py` at `c3c07968`:

```python
def parse_taiex_hist(data):
    if not isinstance(data, dict) or data.get("stat") != "OK": return []
    rows=[]
    for r in data.get("data", []):
        if len(r) >= 5:
            prices=[number(x) for x in r[1:5]]
            if all(x is not None for x in prices):
                rows.append(dict(code="TAIEX", trade_date=roc_date(r[0]), open=prices[0], high=prices[1], low=prices[2], close=prices[3], source="twse"))
    return rows


def parse_fmtqik(data):
    if not isinstance(data, dict) or data.get("stat") != "OK": return {}
    out={}
    for r in data.get("data", []):
        if len(r) >= 4:
            vol, val, trades = (number(x) for x in r[1:4])
            if None not in (vol, val, trades):
                out[roc_date(r[0])]=dict(volume=int(vol), value=int(val), trades=int(trades))
    return out
```

Three inputs raise instead of returning the month's good rows:

1. `{"stat": "OK", "data": null}`: `data.get("data", [])` is `None`, the loop raises `TypeError`.
2. A row whose first cell is not a ROC date (a summary or `--` row): `roc_date` raises `ValueError`.
3. A row that is `null` or a number: `len(r)` raises `TypeError`. (An empty object `{}` has length 0 and is skipped
   today; an object with 5 or more keys raises `KeyError`.)

The only caller, `_index_month` (`stockdemo/export.py:30-40`), catches any exception, prints `TAIEX <yyyy-mm>: <error>`
or `FMTQIK <yyyy-mm>: <error>` to stderr and uses `[]` / `{}` for that month, so one bad row loses every good row of the
month. None of these shapes has been seen from TWSE (live probes, 2026-12-01); the daily run re-reads the month, so a
one-day glitch heals the next day. The fix keeps good rows and still reports a month in which no row has a readable date, so a
change to TWSE's date column or row shape stays visible in the backfill log. A month whose dates read but whose numbers
are all blank is still dropped silently, as today (see My fill-ins 7).

## Change 1 — parsers (`stockdemo/parse.py`)

In both `parse_taiex_hist` and `parse_fmtqik`, keep the existing `stat` check and the existing per-row rules (rows that
are too short, or whose numbers are blank/`--`, are skipped silently, as today). Add:

1. **Missing data list.** `data["data"]` absent or `None` → return `[]` / `{}` (same as today's `{"stat": "OK"}` with no
   `data` key). `data["data"]` present but not a `list` → raise `ValueError("TAIEX data is not a list")` /
   `ValueError("FMTQIK data is not a list")`.
2. **Unreadable row.** A row is *unreadable* if it is not a `list`, or if it is an empty list, or if `roc_date(row[0])`
   raises `ValueError`. Skip it and count it. Check the date before the length and number rules, so a
   short row with a bad date counts as unreadable.
3. **Whole month unreadable.** If `data["data"]` has at least one row (an empty list returns `[]` / `{}`) and every row
   is unreadable, raise
   `ValueError(f"TAIEX: all {n} rows unreadable")` / `ValueError(f"FMTQIK: all {n} rows unreadable")`. `_index_month`
   then logs it exactly as today. If at least one row is readable (even if it is later skipped for short length or blank
   numbers), return the rows that pass, with no exception.

A private helper shared by both parsers is fine (for example one that returns the readable rows with their dates and
raises on the all-unreadable case). Keep the public signatures and return shapes unchanged.

## Change 2 — tests (`tests/test_parse.py`)

Extend `test_taiex_hist_and_fmtqik` (or add `test_taiex_parsers_bad_rows` beside it), using the existing fixtures
`taiex_mi_5mins_hist_202611.json` and `twse_fmtqik_202611.json` (3 good rows each). Keep every existing assertion. Cases,
each for both parsers:

Below, `fx` is the fixture dict, `good` is `fx["data"]`, `row0` is `good[0]`, `d0` is `row0[0]` (its date cell) and
`blank` is `row0` with every cell after the date replaced by `"--"`. "Pre-fix" is what `c3c07968` does (checked by
Claude, Fable and Neon).

| # | Input | Expected | Pre-fix |
|---|---|---|---|
| 1 | `dict(fx, data=None)` | `[]` / `{}` | raises `TypeError` |
| 2 | `dict(fx, data="oops")` | `ValueError` whose message contains `not a list` | returns empty |
| 3 | `dict(fx, data=123)` | `ValueError` whose message contains `not a list` | raises `TypeError` |
| 4 | `dict(fx, data=[])` | `[]` / `{}`, no exception | same (positive control) |
| 5 | `good + [["合計"] + row0[1:]]` | the 3 good rows | raises `ValueError` |
| 6 | `good + [["--"] + row0[1:]]` | the 3 good rows | raises `ValueError` |
| 7 | `good + [None]`, and separately `good + [42]` | the 3 good rows | raises `TypeError` |
| 8 | `good + [{}, [], ["x"]]` | the 3 good rows | same (positive control) |
| 9 | `[["合計"] + row0[1:], None]` | `ValueError` whose message contains `all 2 rows unreadable` | raises `invalid ROC date` |
| 10 | `[["x"], []]` | `ValueError` whose message contains `all 2 rows unreadable` | returns empty |
| 11 | `[["合計"] + blank[1:]]` | `ValueError` whose message contains `all 1 rows unreadable` | returns empty |
| 12 | `[[d0]]` (short row, readable date) | `[]` / `{}`, no exception | same |
| 13 | `[blank, None]` | `[]` / `{}`, no exception (one readable row) | raises `TypeError` |

Cases 10 and 11 pin "date before length and numbers"; case 12 pins that a short row with a readable date is readable
(skipped, not counted). Match messages with `pytest.raises(ValueError, match=...)`.

Assert the good rows by equality with the result of parsing the unmodified fixture (same dates and values), not only by
count. Keep the existing assertions in `test_taiex_hist_and_fmtqik` untouched.

## What NOT to do

- No change to `stockdemo/export.py` (`_index_month` already logs a raised error), `parse_stock_day`, the other parsers,
  `roc_date`, `number`, SQL, dashboards, fixtures, `docs/`, `README.md` or `CHANGELOG.md`. `CHANGELOG.md` is declared by
  the open MA20 dispatch; Claude adds this change's line at release.
- Do not catch `Exception` broadly inside the parsers; skip only the unreadable cases named in Change 1.
- Do not log or print from `parse.py`; it stays pure.
- No network.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | Change 1 |
| `tests/test_parse.py` | Change 2 |

## Contract readers

`parse_taiex_hist` / `parse_fmtqik` (by `git grep -n -E 'parse_taiex_hist|parse_fmtqik' c3c07968`):

- `stockdemo/export.py:5` imports both; `stockdemo/export.py:33` and `:37` (`_index_month`) call them inside
  `try/except Exception` and log the message. Unchanged: return shapes are the same; the new `ValueError` messages reach
  the same log line (`TAIEX <yyyy-mm>: TAIEX: all N rows unreadable`).
- `tests/test_parse.py:88-101` (`test_taiex_hist_and_fmtqik`): existing assertions stay true (the `broken` case keeps one
  good row; `{"stat": "OK"}` with no `data` still returns `[]`).
- Writers: none (pure functions).

## My fill-ins (beyond the operator's words; operator: keep or cut)

1. **A month with no readable row still raises**, so the backfill log keeps naming it. The bug doc's fix option 1 skipped
   bad rows only; skipping everything silently would hide a TWSE format change (every row unreadable → an empty month
   with no log line).
2. **`data` that is not a list raises**, for the same reason; `null` returns empty to match today's missing-key case.
3. **`parse_stock_day` is left alone**, although it has the same `data.get("data", [])` / unguarded `roc_date` pattern:
   a failure there already falls back to FinMind per stock, and the triaged bug is TAIEX only.
4. **No `CHANGELOG.md` edit by the worker**: the file is declared by the open MA20 dispatch (one build dispatch per file).
5. **Priority stays as captured** (P3 proposed, P2 by Neon) until the operator decides; it does not change this spec.
6. **Behaviour change:** a month made only of empty or short bad-date rows now raises (and is logged) instead of returning
   empty silently (Fable review finding 3).
7. **Accepted limits** (silent before and after this change; a skipped-row count needs an `export.py` or return-shape
   change, a separate spec): a month whose dates all read but whose numbers are all blank returns empty with no log line;
   a month that loses some but not all rows (for example 19 of 20 unreadable) logs nothing.

## Acceptance

```yaml
must:
  - id: M1
    text: "one unreadable row (bad date, non-list, empty list, short row with bad date) no longer drops the month: both parsers return the month's other rows, equal to parsing the clean month"
  - id: M2
    text: "data null returns empty without an exception in both parsers; data that is not a list raises ValueError"
  - id: M3
    text: "a month whose rows are all unreadable raises ValueError naming the count, so _index_month logs it as before"
  - id: M4
    text: "existing behaviour is unchanged where a row has a readable date: short rows and blank or -- numbers are skipped silently; stat not OK and data null or [] return empty; the existing test assertions pass unmodified"
must_not:
  - id: N1
    text: "a month with one row whose first cell is not a ROC date loses its good rows"
    red_on_prefix: "c3c07968: roc_date raises ValueError, the new case expecting 3 rows fails"
  - id: N2
    text: "data null raises"
    red_on_prefix: "c3c07968: iterating None raises TypeError, the new case expecting [] / {} fails"
  - id: N3
    text: "a None or number row (None, 42) raises"
    red_on_prefix: "c3c07968: len(None) and len(42) raise TypeError, case 7 fails (each input separately)"
  - id: N4
    text: "a month where every row is unreadable returns empty with no exception (silent loss of a TWSE format change)"
    red_on_prefix: "case 9 is an invariant on c3c07968 (it raises invalid ROC date today); cases 10 and 11 are red on c3c07968 (it returns empty); a mutant that skips unreadable rows without the all-unreadable raise fails cases 9-11"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    kind: offline
    command: "make test-all in the task worktree under the pinned toolchain; cases 1-3, 5-7, 10, 11, 13 red on c3c07968 parse.py; N4 mutant red; mutants for length-before-date and short-good-date-counted-unreadable each fail a case; existing assertions in test_taiex_hist_and_fmtqik untouched"
    intent: "With saved copies of a TWSE month that contain one unreadable row or an empty answer, the TAIEX chart and turnover bars keep every other day of that month instead of losing the whole month, and a month in which no row has a readable date is still reported in the backfill log. A month whose dates read but whose numbers are all blank is still dropped without a log line, as today."
  - id: E2
    proves: [M4]
    kind: live
    command: "After the v0.0.9 hub-deploy, Claude read-only over ssh m5-air.local: psql in stock-demo-pg-0 — index_bar TAIEX row count and month count are not lower than before the deploy (200 rows / 11 months on 2026-12-02) and max(trade_date) equals daily_bar's; the backfill hook's export log (`kubectl -n stock-demo logs job/stock-demo-backfill -c export`) and the first daily CronJob pod log after the deploy have no line starting `TAIEX ` or `FMTQIK `"
    intent: "On the hub after the v0.0.9 deploy, the TAIEX chart keeps its full history and the backfill log shows no new TAIEX or turnover errors."
interface:
  - "stockdemo/parse.py parse_taiex_hist(data) -> list[dict], parse_fmtqik(data) -> dict[date, dict]; ValueError on non-list data or an all-unreadable month"
  - "make test-all (lint, pytest, make test-sql in postgres:17-alpine)"
```

## Worker environment

- Repo tw-stock-demo, task branch from `v0.0.9`. No network. `make test` runs offline; `make test-sql` needs docker and
  may be unavailable in the sandbox: say so, and Claude runs it.

## Worker definition of done

- Change 1 and Change 2 only, in the two files listed; `make lint` and `make test` green (and `make test-sql` if docker is
  available).
- Last message: the diff summary, the exact test commands and their pass/fail counts, and anything you could not run.

## Review dispositions (rev 1 → rev 2, 2026-12-02)

Fable (blind, `claude-fable-5-2`, APPROVE WITH NITS) and Neon (blind, `gemini-4-neon-medium` via `--role review`,
NEEDS FIXES). Claude re-ran the key pre-fix claims against `c3c07968` before applying (all confirmed).

| Finding | Disposition |
|---|---|
| Fable 1, Neon 2: date-before-length not pinned | **Applied**: cases 10, 11 (red pre-fix) and 12 |
| Fable 2, Neon 1: `data=None` ambiguous; `"oops"` passes via the all-unreadable path | **Applied**: cases 1-3 written as `dict(fx, data=...)`, `not a list` message matched, `123` added |
| Fable 3: M4/N4 overstate; months of only short rows change behaviour | **Applied**: M4, N4 reworded; fill-in 6 |
| Fable 4: `{}` row does not raise pre-fix | **Applied**: N3 and Why item 3 corrected; case 7 split; case 8 is a positive control |
| Fable 5: intent wider than the design | **Applied**: E1 intent narrowed (needs re-approval); fill-in 7 records the silent limits |
| Fable 6: worker gate lacks lint | **Applied**: definition of done |
| Fable 7: list vs tuple | **Applied**: `list` only |
| Fable 8: case 8 order unspecified | **Applied**: case 13 |
| Fable 9: E2 log unnamed | **Applied**: backfill hook export log and first daily pod log, `TAIEX ` / `FMTQIK ` prefix |
| Fable 10: no Intent approved line | **Applied**: operator approved rev 2 intents 2026-12-02 |
| Neon 3: `data=[]` uncovered | **Applied**: case 4 |
| Neon 4: tuple wording; E1 "additions only" | **Applied** (list only; "existing assertions untouched") |

## Live check (Claude, 2026-12-02 ~23:45Z, read-only over ssh m5-air.local)

Hub on `deploy/hub` `b1f95032` (tw-stock-demo pin `3866f608`, v0.0.9b, includes v0.0.9); ArgoCD `hub-tw-stock-demo`
sync Succeeded after the `stock-demo-backfill` hook (succeeded 1).

- `index_bar` TAIEX: 200 rows, 11 months, max(trade_date) 2026-12-02 = `daily_bar` max (not lower than pre-deploy 200/11).
- Backfill hook export log: 11 lines, 0 starting `TAIEX ` or `FMTQIK `. The first daily CronJob pod log after the
  deploy is still to read (next run 2026-12-03 07:30Z).
- TREND_SQL: 11 rows (TAIEX 加權指數 first + 10 stocks), all dated 2026-12-02, no 資料不足. Signals: 偏多 2454;
  偏空 2303, 2317, 2881; 整理 the rest. Run as the pod's `POSTGRES_USER`, not `grafana_ro` (the spec's wording); the
  query is read-only either way.
- Deployed ConfigMap: panel 10 `table` "均線趨勢 (MA20)" at {x 0, y 33, w 24, h 13} with the signal override; panel 11
  `stat` "均線趨勢 ${code:text}" at {x 8, y 30, w 16, h 3}.
- Still open: the operator's look at the table and tile colours in Grafana; 5 codes show no name (2303, 2308, 2412, 2881,
  3711): that is the v0.0.8 names check (V8-E2), waiting on the 2026-12-03 07:30Z run.
