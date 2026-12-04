# tw-stock-demo v0.0.14a — PR #16 review fixes: tests that catch flat-day, all-flat RSI and oversold bugs

**Status:** READY rev 1 — intents approved; Neon spec review running
**Parent:** [`tw-stock-demo-v0.0.14-signal-scorecard.md`](tw-stock-demo-v0.0.14-signal-scorecard.md) (landed `e736a48` on `v0.0.14`). Everything you need is in this file.
**Source:** blind Neon review `tsd-pr16-neon-review` of PR #16 (2026-12-04, NEEDS FIXES), findings 1, 2 and 5. Claude confirmed finding 1: the four mutants it names all pass every test on `e736a48` (evidence below).
**Approval:** operator, 2026-12-04 — merge is blocked until the PR #16 review is addressed (operator: "please don't allow merge until review complete")
**Repo / branch:** `wilddog64/tw-stock-demo`, task branch from `v0.0.14` (`e736a48`)
**Risk:** low (tests and one doc; no dashboard or SQL change)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-12-04
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (rev 1 intent E1 as sent 2026-12-04)

## Why

Panel 5's SQL is correct: Claude's independent implementation matches it on 226 cases. But four rules have no test that
can fail. On `e736a48`, each of these SQL mutants passes the whole `make test-sql` suite (`5 passed`):

| Mutant | Spec rule it breaks |
|---|---|
| `next_close>close` → `next_close>=close` (×2) | an unchanged next close is a miss, and not an up day |
| delete `WHEN rec.al=0 AND rec.ag=0 THEN 50::numeric ` | RSI is 50 when avg_gain = avg_loss = 0 (without it the query divides by zero) |
| delete ` AND k>20` | KD reads 偏空 only when K > 20 |
| delete `rsi>=30 AND ` | RSI reads 偏空 only when RSI ≥ 30 |

The test fixtures never have a flat next close where a rate is shown, never 15 flat rows, and never K ≤ 20 or RSI < 30.

## Changes

### 1. `tests/test_sql.py`: three new hand cases

Each case is compared cell by cell with `scorecard_reference` in `test_dashboard_sql_against_postgres`, and spot-checked
with literal values as below. Reset the TAIEX rows between cases, as the existing cases do.

- **`plateau`:** `scorecard_fixture()` with rows 100–109 (0-based) all set to row 99's close. Keep each row's high and low
  around its own close, as the fixture does.
  - Assert that the baseline `N` is 219 and that the reference has at least one pair with `next close == close` where
    both baseline rates are shown.
  - Literal: the 合計 `bull_rate` and `bear_rate` equal the reference strings. Compute them once with the reference
    and write the literal strings into the test, so they are frozen values and not recomputed at test time.
- **`all_flat`:** 16 rows with `close = high = low = 100` and non-null `value`.
  - The query must run without error.
  - Literal: the RSI row reads `中性`.
  - Literal: the KD row reads `中性`. RSV = 50 on every row, so K = D = 50.
- **`decline`:** 30 rows with `close = 200 − n` for n = 1…30, `high = close + 1`, `low = close − 1`, and non-null
  `value`.
  - Assert, through the reference, that the newest row has K ≤ 20 and RSI < 30.
  - Literal: the newest KD reading is `中性` and the newest RSI reading is `中性`.

Add the reference helper you need to expose K and RSI for the `decline` assertion. Add it to the reference, not to the
SQL.

### 2. `tests/test_sql.py`: literal check on the lagged-null case (finding 5)

In the existing null-at-N−7 case, add `assert actual[4] == [<the reference's exact row 4 for that case>]`, written as a
literal list. Compute the value with the reference once and paste it in.

### 3. `tests/test_assets.py`: matcher id (finding 5)

In `test_taiex_scorecard_panel_contract`, assert that every override matcher has `matcher["id"] == "byName"`.

### 4. `docs/data-model.md`: table fix (finding 2)

- Add the missing closing `|` on the share table's panel 5 row.
- Move `## Share dashboard` after the two trailing paragraphs of the main dashboard section (institutional net flows,
  datasources), so those paragraphs stay under the main dashboard heading.
- Remove the extra blank lines the move leaves.

## Not taken (with reason)

- **Finding 3 (RSI 100 → 50 mutant):** equivalent on the panel's output. RSI 100 and RSI 50 both read `中性` by the
  spec, and the mutant does not change `ag`/`al`, so the following rows are unchanged. No displayed cell can differ.
- **Finding 4** (JSON indentation, unused SQL columns): cosmetic. Changing the SQL would reopen its verification.
- **Finding 5, `getcontext().prec` at import:** test hygiene only. Leave as is.

## Files

| File | Change |
|---|---|
| `tests/test_sql.py` | `plateau`, `all_flat`, `decline` cases; literal row-4 assert in the lagged-null case; reference helper for K/RSI |
| `tests/test_assets.py` | `byName` matcher assert |
| `docs/data-model.md` | table pipe; section order |

## What NOT to do

- Do not change `dashboards/`, `sql/`, `stockdemo/` or `deploy/`.
- Do not change `scorecard_reference`'s existing outputs. Only add the K/RSI helper.
- Do not compute expected literal strings at test time from the SQL.
- Do not remove or weaken any existing assertion.
- Do not commit.

## Worker gate

`make lint && REQUIRE_PROMTOOL=1 REQUIRE_NODE=1 python3 -m pytest -q -rs tests`. Without Postgres the SQL test skips,
so also run each new case through `scorecard_reference` standalone and check that it is self-consistent. Claude runs
`make test-all` with Docker.

## Acceptance

```yaml
must:
  - id: M1
    text: The plateau, all_flat and decline cases run panel 5's SQL against Postgres and match scorecard_reference cell for cell, with the literal values above; the lagged-null case asserts row 4 literally; every panel 5 override matcher is byName; docs/data-model.md has the pipe and section order fixed.
must_not:
  - id: N1
    text: An unchanged next close is never counted as a hit or as an up/down day.   # red on the next_close>=close mutant (x2)
  - id: N2
    text: All-flat rows never make the panel query fail or read other than 中性 for RSI.   # red on the mutant deleting the al=0 AND ag=0 case
  - id: N3
    text: KD never reads 偏空 at K <= 20.   # red on the mutant deleting AND k>20
  - id: N4
    text: RSI never reads 偏空 below 30.   # red on the mutant deleting rsi>=30 AND
interface:
  - tests only; panel 5 rawSql unchanged
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2, N3, N4]
    command: Claude runs make test-all (Docker test-sql) outside the sandbox on the task branch; each of the four mutants applied to dashboards/tw-stock-taiex.json (count proven) makes make test-sql red; the dashboard JSON and SQL are byte-identical to e736a48
    intent: "Proves before merge that the tests now catch a miscounted flat day, a crash on a completely flat stretch, and wrong 偏空 readings in an oversold market."
```
