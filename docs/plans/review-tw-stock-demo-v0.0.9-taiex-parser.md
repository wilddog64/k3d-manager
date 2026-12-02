# Blind spec review brief — tw-stock-demo v0.0.9 TAIEX parser bad-row fix

**Status:** review brief, 2026-12-02
**Repo / branch:** `tw-stock-demo`, `v0.0.9` (`c3c07968`), read only
**Intent approved:** operator, 2026-12-02
**Intent approval words:** "write spec for second. Be sure to have fable and neon review"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The spec below (rev 1, inlined in full). The code it changes is in this worktree: `stockdemo/parse.py`
(`parse_taiex_hist`, `parse_fmtqik`, `roc_date`, `number`), its only caller `stockdemo/export.py` (`_index_month`,
lines 30-40), and `tests/test_parse.py` (`test_taiex_hist_and_fmtqik`, lines 88-101) with fixtures
`tests/fixtures/taiex_mi_5mins_hist_202611.json` and `tests/fixtures/twse_fmtqik_202611.json`. Read them; do not trust
the spec's quotes.

## Files

| File | Change |
|---|---|
| `stockdemo/parse.py`, `stockdemo/export.py`, `tests/test_parse.py`, `tests/fixtures/*` | read only |

## Questions

1. **Correctness:** does Change 1 as written keep every good row in each case of the Change 2 table, for both parsers?
   Any input shape that still raises unexpectedly, or that is now silently dropped when it should not be?
2. **Design:** is "raise when every row is unreadable" the right signal (vs. skipping silently, vs. logging a count)?
   Is "readable" defined tightly enough that a worker cannot implement it two different ways?
3. **Acceptance:** is each `must_not` red on the pre-fix code as stated (N1-N3), and is N4 correctly an invariant
   pinned by the named mutant? Do the Change 2 cases prove M1-M4? Is any existing assertion at risk?
4. **Scope:** anything in "What NOT to do" or "My fill-ins" that is wrong, missing, or should be cut? Is leaving
   `parse_stock_day` alone right?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings, each with severity
(blocker / should / nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.

---

## The spec (rev 1, inlined)

## tw-stock-demo v0.0.9 — TAIEX parsers keep a month's good rows when one row is unreadable

**Status:** DRAFT rev 1 — awaiting Fable and Neon blind reviews, then operator intent approval; not dispatched
**Source:** [`docs/tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md`](../tw-stock-demo/bugs/2026-12-01-tw-stock-demo-taiex-parser-drops-month-on-bad-row.md) (Neon PR #9 review finding 4)
**Approval:** operator, 2026-12-01 — "so we do (b) and fix P3 at v0.0.9?"; 2026-12-02 — "write spec for second. Be sure to have fable and neon review"
**Project / version:** OOB `tw-stock-demo`, `v0.0.9` (second change of the release, beside `tw-stock-demo-v0.0.9-ma20-trend.md`)
**Repo / branch:** `wilddog64/tw-stock-demo`, own task branch from `v0.0.9` (`c3c07968`, the v0.0.8 merge), landed onto `v0.0.9`
**Risk:** low. Two pure parser functions and their test; no SQL, dashboard, deploy or loader change.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-02
Everything the worker needs is in this file.

### Why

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
3. A row that is not a list (`null`, a number, an object): `len(r)` raises `TypeError`.

The only caller, `_index_month` (`stockdemo/export.py:30-40`), catches any exception, prints `TAIEX <yyyy-mm>: <error>`
or `FMTQIK <yyyy-mm>: <error>` to stderr and uses `[]` / `{}` for that month, so one bad row loses every good row of the
month. None of these shapes has been seen from TWSE (live probes, 2026-12-01); the daily run re-reads the month, so a
one-day glitch heals the next day. The fix keeps good rows and still reports a month that cannot be read at all, so a real
TWSE format change stays visible in the backfill log.

### Change 1 — parsers (`stockdemo/parse.py`)

In both `parse_taiex_hist` and `parse_fmtqik`, keep the existing `stat` check and the existing per-row rules (rows that
are too short, or whose numbers are blank/`--`, are skipped silently, as today). Add:

1. **Missing data list.** `data["data"]` absent or `None` → return `[]` / `{}` (same as today's `{"stat": "OK"}` with no
   `data` key). `data["data"]` present but not a `list` → raise `ValueError("TAIEX data is not a list")` /
   `ValueError("FMTQIK data is not a list")`.
2. **Unreadable row.** A row is *unreadable* if it is not a `list`/`tuple`, or if `roc_date(row[0])` raises `ValueError`
   (an empty list counts as unreadable). Skip it and count it. Check the date before the length and number rules, so a
   short row with a bad date counts as unreadable.
3. **Whole month unreadable.** If `data["data"]` has at least one row and every row is unreadable, raise
   `ValueError(f"TAIEX: all {n} rows unreadable")` / `ValueError(f"FMTQIK: all {n} rows unreadable")`. `_index_month`
   then logs it exactly as today. If at least one row is readable (even if it is later skipped for short length or blank
   numbers), return the rows that pass, with no exception.

A private helper shared by both parsers is fine (for example one that returns the readable rows with their dates and
raises on the all-unreadable case). Keep the public signatures and return shapes unchanged.

### Change 2 — tests (`tests/test_parse.py`)

Extend `test_taiex_hist_and_fmtqik` (or add `test_taiex_parsers_bad_rows` beside it), using the existing fixtures
`taiex_mi_5mins_hist_202611.json` and `twse_fmtqik_202611.json` (3 good rows each). Keep every existing assertion. Cases,
each for both parsers:

| Input (built from the fixture) | Expected |
|---|---|
| `data` = `None` | `[]` / `{}` |
| `data` = `"oops"` (not a list) | `ValueError` |
| fixture rows + a copy of the first fixture row with only its first cell replaced by `"合計"` | the 3 good rows, no exception |
| fixture rows + a copy of the first fixture row with only its first cell replaced by `"--"` | the 3 good rows |
| fixture rows + `None` + `42` + `{}` + `[]` | the 3 good rows |
| fixture rows + a short row with a bad date (`["x"]`) | the 3 good rows |
| only unreadable rows (`[["合計", "1", "2", "3", "4"], None]`) | `ValueError` whose message contains `all 2 rows unreadable` |
| one readable row whose numbers are `--` plus one unreadable row | `[]` / `{}`, no exception (one readable row exists) |

Assert the good rows by equality with the result of parsing the unmodified fixture (same dates and values), not only by
count. The bad-date rows must keep the good row's numbers: today's code checks length and numbers before the date, so a
bad-date row with blank numbers would be skipped by the old code too and the case would not fail before the fix.

### What NOT to do

- No change to `stockdemo/export.py` (`_index_month` already logs a raised error), `parse_stock_day`, the other parsers,
  `roc_date`, `number`, SQL, dashboards, fixtures, `docs/`, `README.md` or `CHANGELOG.md`. `CHANGELOG.md` is declared by
  the open MA20 dispatch; Claude adds this change's line at release.
- Do not catch `Exception` broadly inside the parsers; skip only the unreadable cases named in Change 1.
- Do not log or print from `parse.py`; it stays pure.
- No network.

### Files

| File | Change |
|---|---|
| `stockdemo/parse.py` | Change 1 |
| `tests/test_parse.py` | Change 2 |

### Contract readers

`parse_taiex_hist` / `parse_fmtqik` (by `git grep -n -E 'parse_taiex_hist|parse_fmtqik' c3c07968`):

- `stockdemo/export.py:5` imports both; `stockdemo/export.py:33` and `:37` (`_index_month`) call them inside
  `try/except Exception` and log the message. Unchanged: return shapes are the same; the new `ValueError` messages reach
  the same log line (`TAIEX <yyyy-mm>: TAIEX: all N rows unreadable`).
- `tests/test_parse.py:88-101` (`test_taiex_hist_and_fmtqik`): existing assertions stay true (the `broken` case keeps one
  good row; `{"stat": "OK"}` with no `data` still returns `[]`).
- Writers: none (pure functions).

### My fill-ins (beyond the operator's words; operator: keep or cut)

1. **A month with no readable row still raises**, so the backfill log keeps naming it. The bug doc's fix option 1 skipped
   bad rows only; skipping everything silently would hide a TWSE format change (every row unreadable → an empty month
   with no log line).
2. **`data` that is not a list raises**, for the same reason; `null` returns empty to match today's missing-key case.
3. **`parse_stock_day` is left alone**, although it has the same `data.get("data", [])` / unguarded `roc_date` pattern:
   a failure there already falls back to FinMind per stock, and the triaged bug is TAIEX only.
4. **No `CHANGELOG.md` edit by the worker**: the file is declared by the open MA20 dispatch (one build dispatch per file).
5. **Priority stays as captured** (P3 proposed, P2 by Neon) until the operator decides; it does not change this spec.

### Acceptance

```yaml
must:
  - id: M1
    text: "one unreadable row (bad date, non-list, empty list, short row with bad date) no longer drops the month: both parsers return the month's other rows, equal to parsing the clean month"
  - id: M2
    text: "data null returns empty without an exception in both parsers; data that is not a list raises ValueError"
  - id: M3
    text: "a month whose rows are all unreadable raises ValueError naming the count, so _index_month logs it as before"
  - id: M4
    text: "existing behaviour is unchanged: short rows and blank or -- numbers are skipped silently; stat not OK returns empty; the existing test assertions pass unmodified"
must_not:
  - id: N1
    text: "a month with one row whose first cell is not a ROC date loses its good rows"
    red_on_prefix: "c3c07968: roc_date raises ValueError, the new case expecting 3 rows fails"
  - id: N2
    text: "data null raises"
    red_on_prefix: "c3c07968: iterating None raises TypeError, the new case expecting [] / {} fails"
  - id: N3
    text: "a non-list row (None, 42, {}) raises"
    red_on_prefix: "c3c07968: len(None) raises TypeError, the new case fails"
  - id: N4
    text: "a month where every row is unreadable returns empty with no exception (silent loss of a TWSE format change)"
    red_on_prefix: "invariant on c3c07968 (it raises today); pinned by the new case — mutant that skips unreadable rows without the all-unreadable raise passes every pre-fix test and fails only the new case"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4]
    kind: offline
    command: "make test-all in the task worktree under the pinned toolchain; the new cases red on c3c07968 parse.py for N1-N3; N4 mutant red; existing test_taiex_hist_and_fmtqik assertions unmodified (git diff shows additions only in that test)"
    intent: "With saved copies of a TWSE month that contain one unreadable row or an empty answer, the TAIEX chart and turnover bars keep every other day of that month instead of losing the whole month, and a month where no row can be read is still reported in the backfill log, so a real TWSE format change cannot go unnoticed."
  - id: E2
    proves: [M4]
    kind: live
    command: "After the v0.0.9 hub-deploy, Claude read-only over ssh m5-air.local: psql in stock-demo-pg-0 — index_bar TAIEX row count and month count are not lower than before the deploy (200 rows / 11 months on 2026-12-02) and max(trade_date) equals daily_bar's; the backfill export log has no TAIEX or FMTQIK lines"
    intent: "On the hub after the v0.0.9 deploy, the TAIEX chart keeps its full history and the backfill log shows no new TAIEX or turnover errors."
interface:
  - "stockdemo/parse.py parse_taiex_hist(data) -> list[dict], parse_fmtqik(data) -> dict[date, dict]; ValueError on non-list data or an all-unreadable month"
  - "make test-all (lint, pytest, make test-sql in postgres:17-alpine)"
```

### Worker environment

- Repo tw-stock-demo, task branch from `v0.0.9`. No network. `make test` runs offline; `make test-sql` needs docker and
  may be unavailable in the sandbox: say so, and Claude runs it.

### Worker definition of done

- Change 1 and Change 2 only, in the two files listed; `make test` green (and `make test-sql` if docker is available).
- Last message: the diff summary, the exact test commands and their pass/fail counts, and anything you could not run.
