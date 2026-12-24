# tw-stock-demo v0.0.21 child Q — today's running market turnover

**Status:** LANDED — tw-stock-demo@4913b019 2026-12-20, offline tested, live check QV-E2 PASS 2026-12-22 (operator accepted); rev 2, 2026-12-20 (Claude); Neon blind review of rev 1 (READY WITH FIXES, `docs/reviews/2026-12-20-tw-stock-child-p6-q1-neon.md`), all findings taken over; intents approved
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "yes" (operator, 2026-12-20, to "Do you approve all four checks (QV-E1, QV-E2, PT-E1 and PT-E2) so Luna can start on the live turnover part?")
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; **needed by:** child P (`docs/plans/tw-stock-demo-v0.0.21-child-p-live-page-turnover-and-tables.md`)
**Customer request:** the friend, 2026-12-20 18:36 PST: "成交金額應即時跳動, 是從開盤累積到當下的數字" (turnover must move live: the total from the open to now)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo --branch v0.0.21`; **Verifier:** Claude
**Risk:** low (a new table and a new thread; the price path does not change)

## Goal

While the market is open, the database holds today's market turnover from the open to now, read from the exchange every 30 s. If it cannot be read, the live price goes on as before.

## Facts (Claude, m4, 2026-12-21 Taipei time)

| # | Fact | Proof |
|---|---|---|
| F1 | `https://mis.twse.com.tw/stock/api/getChartOhlcStatis.jsp?ex=tse&ch=t00.tw&fqy=1` answers with `staticObj`: `key` `tse_20261221`, `tz` the turnover in NT$ as text. About 10:40: `412444947630`; about 50 s later: `414565194260` | captures in tw-stock-demo `docs/plans/v0.0.21-child-p/twse-turnover-20261221-1040.json` and `-1041.json` |
| F2 | `staticObj.tv` (volume, 1000 shares) and `tr` (trades) agree with `m` and `r` of `getStockInfo.jsp`, which carry the exchange's time: `tv` 5,646,552 lies between `m` 5,587,068 at 10:38:00 and 5,653,927 at 10:40:00 | same time, same host |
| F3 | `infoArray[0]` in the same answer is older (`t` 10:34:35 in both captures, `v` 402329, in millions) and does not move. Do not use it | captures |
| F4 | `staticObj` has no time of its own, only the date in `key`. The answer says `userDelay` 15000 (ms) | captures |
| F5 | The answer starts with empty lines and is about 7 KB at 10:40 (95 one-minute rows) | captures |
| F6 | The final daily value is higher than the value at 13:30: 2026-12-18 1,021,188 million at 13:30:00 and 1,059,704 million for the day | `MI_5MINS`, `FMTQIK` |
| F7 | The writer already reads this exchange host from the demo host, at most once a minute, when a price is missing | `stockdemo/index_live.py:18,200-222` |
| F8 | Three requests at the same moment from m4 got no answer; single requests a few seconds apart did | 2026-12-21 10:39 |
| F9 | After the close the live total equals the official total at 13:30 (not the final daily value, which is higher, F6): `tz` 724,996,261,440 at 13:34 and again at 14:35; the exchange's 5-second table (`MI_5MINS`) ends at 13:30:00 with 724,996 million. That table stays at 644,325 million during the last seconds before 13:30:00, then takes the closing auction. The daily table (`FMTQIK`) had no row for the day yet at 14:35, so it is not compared | `~/.local/share/k3d-manager/captures-backup/2026-12-21-twse-live-turnover/` (`ohlc_close.json`, `ohlc_1435.json`, `five_1435.json`, `fmtqik_1435.json`), added after landing |

## Change

### 1. `sql/index_live.sql`

New table, after `index_live_status`; the grant line for `grafana_ro` also names it:

```sql
CREATE TABLE IF NOT EXISTS index_live_value (
  code text NOT NULL,
  trade_date date NOT NULL,
  value bigint NOT NULL CHECK (value > 0),
  seen_at timestamptz NOT NULL,
  PRIMARY KEY (code, trade_date)
);
```

### 2. `stockdemo/index_live.py`

- `VALUE_URL` = F1. `fetch_value()` reads it with `timeout=5`, at most 256 KB + 1 byte.
- `parse_value(body, today)` returns the turnover as an integer. It raises `ValueError` when: the body is over 256 KB or not a JSON object; `staticObj.key` is not `tse_` plus today as `YYYYMMDD`; `staticObj` is not an object; `tz` is not text that matches `[0-9]{1,15}` in full (ASCII digits); the number is 0.
- `class ValueWriter(work="/work", clock=None, fetch=None, monotonic=None)`, defaults and time zone as in `Writer`, with one method `round()`: from 09:00:00 to 13:40:00 Taipei, Monday to Friday, it asks at most once in 30 s and writes `value.csv` with `atomic_text` (`code,trade_date,value,seen_at`, `TAIEX`, `seen_at` = the clock when the answer came). It never writes a value lower than the last one of the same day; an equal value is written, with the new `seen_at`. A new day starts with no last value. An error prints `index-live turnover refused: <type>` once per error type until the next success (as `Writer.log_refusal`), keeps the last file, and waits 30 s like a success.
- `__main__` starts `ValueWriter` in one daemon thread that calls `round()` and sleeps 2 s; an exception never ends the thread. `Writer` does not change.

### 3. `stockdemo/index_live_load.sh`

`load_value`, same shape as `load_row` (snapshot, compare, stage table, upsert into `index_live_value` with `WHERE excluded.value >= index_live_value.value`, so a restart cannot store a lower number, `value.loaded`). `round` calls it after `load_status`. If it fails, it prints one line and the round still succeeds, so a turnover fault never counts to the 30 failed rounds. The one-minute cleanup also deletes `index_live_value` rows older than 10 days.

### 4. `CHANGELOG.md`

One line under the first `## v0.0.21 (unreleased)` heading.

## Tests (each by this name)

`tests/test_index_live.py`:
1. `test_value_from_recorded_answers` — both captures, copied to `tests/fixtures/`, give the F1 numbers for 2026-12-21.
2. `test_value_refuses_bad_answers` — yesterday's `key`; missing `staticObj`; `tz` missing, a number, negative, empty, `0`, 16 digits, `12a`; body too big; not JSON. Control: the unchanged capture is accepted.
3. `test_value_asked_every_30_seconds_in_session_only` — no ask at 08:59:59, on a Saturday and at 13:40:01; asks at 09:00:00 and 13:40:00; no second ask after 29 s, one after 30 s; the same after an error. Saturday is tested at 10:00:00, and 13:40:01 and Saturday each on a new `ValueWriter`, so the 30 s rule cannot hide the window.
4. `test_value_never_goes_down_and_new_day_starts_empty`.
5. `test_value_error_keeps_the_last_file_and_logs_once`.
6. `test_price_writer_never_asks_for_turnover` — a full `Writer.ingest()` writes `row.csv` and `status.csv` and never calls `fetch_value`.

`tests/test_sql.py`:
7. `test_index_live_value_table_and_grant` — create `grafana_ro` by hand, without `sql/roles.sql` and without default privileges, then run `sql/index_live.sql`: `grafana_ro` can read the new table and cannot write it; running the file twice gives no error; also on a database that has the old two tables with rows.
8. `test_value_load_and_fault` — `value.csv` arrives in the table and an update replaces it; a broken `value.csv` leaves price and status loading, for at least 31 counted rounds (count status updates, no fixed sleep), with the loader still running; a lower value for the same day does not replace a higher one; a later good file is loaded.
9. `test_index_live_value_cleanup` — 11 days old goes, 10 days old stays.

Existing tests: none should change. If one must, stop and report.

## Mutants (Claude, one at a time)

1. `key` not checked. (2)  2. `infoArray` `v` used. (1)  3. The lower value written. (4)  4. 30 s changed to 5 s. (3)  5. `load_value` failure returned from `round`. (8)  6. Grant without the new table. (7)  7. Window without the weekday check. (3)

## Files

| File | Change |
|---|---|
| `sql/index_live.sql` | 1 |
| `stockdemo/index_live.py` | 2 |
| `stockdemo/index_live_load.sh` | 3 |
| `CHANGELOG.md` | 4 |
| `tests/test_index_live.py` | tests 1-6 |
| `tests/test_sql.py` | tests 7-9 |
| `tests/fixtures/twse-turnover-20261221-1040.json`, `tests/fixtures/twse-turnover-20261221-1041.json` | the two captures |

## Contract readers

| Contract | Readers and writers |
|---|---|
| table `index_live_value` | writer: `stockdemo/index_live_load.sh`; readers: live dashboard panels 1 and 5 (child P) as `grafana_ro` |
| `/work/value.csv` | writer: `stockdemo/index_live.py`; reader: `stockdemo/index_live_load.sh`; same `emptyDir` as `row.csv`, `deploy/demo-host/app/index-live.yaml` |
| the exchange's page server | readers: `index_live.py` (price page, at most once a minute), now also turnover, once in 30 s, 09:00 to 13:40 |

## What NOT to do

- No change to `Writer`, `index_live`, `index_live_status`, `index_live_display`, dashboards, `deploy/`, or the collector.
- No request to the real exchange in tests. No live cluster access. Leave the changes uncommitted.

## Acceptance

```yaml
must:
  - id: QV-M1
    text: During the session the database holds today's turnover from the open to now, at most about a minute old.
must_not:
  - id: QV-N1
    text: A turnover fault stops or delays the live price.
  - id: QV-N2
    text: Turnover of another day, or a lower number than before, is stored for today.
  - id: QV-N3
    text: The exchange is asked for turnover more than once in 30 seconds or outside 09:00 to 13:40.
evidence:
  - id: QV-E1
    proves: [QV-M1, QV-N1, QV-N2, QV-N3]
    mode: offline
    intent: Tests with real recorded answers show that today's turnover is stored, that wrong or old answers are refused, that the exchange is asked at most every 30 seconds during trading, and that a turnover fault never stops the live price.
    command: python3 -m pytest -q tests/test_index_live.py && make test-sql
  - id: QV-E2
    proves: [QV-M1]
    mode: live
    intent: After the update, during Taipei trading hours, I read the stored turnover twice and compare it with the exchange's own page.
interface:
  - "Postgres table index_live_value on the demo host"
```

### QV-E2 result (Claude, 2026-12-22 19:30 Taipei; TWSE `MI_5MINS?date=20261222`, 累積成交金額 in 百萬元)

| Time | TWSE | Dashboard | Diff |
|---|---|---|---|
| 09:02:45 | 408億 (40,798) | 357億 | −51億 (−12.5%) |
| 09:05:55 | 615億 (61,464) | 608億 | −7億 (−1.1%) |
| 09:06:00 | 621億 (62,051) | 672億 (label "09:06") | +51億 (+8.3%) |

Close 13:30: 7,072億 (707,186). At 09:05:55 the two agree within 1.1%. The 09:02:45 gap looks like lag in the
stored rows during the opening minutes. The 672億 is above TWSE's 09:06:00 value, so that reading likely came from a
later second inside 09:06 (the dashboard label shows minutes only). **Verdict (Claude): PASS with a note.** Waiting on:
operator OK.
**Operator:** accepted PASS, 2026-12-22 ("yes to all").
