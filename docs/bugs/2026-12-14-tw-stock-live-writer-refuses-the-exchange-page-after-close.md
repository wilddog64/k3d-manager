# tw-stock-demo: the live writer refuses the exchange's page after the close

**Status:** LANDED — tw-stock-demo `960e1d5c` on `v0.0.21` (2026-12-15, Luna `tw-post-close-luna`, Claude verified: 223 passed, 5 new tests red on pre-fix, 6/6 mutants caught; mark offline_tested); live check after the operator's redeploy
**Priority:** P2
**Introduced by:** e1dafcf7 (tw-stock-demo)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (both, the spec)
**Waiting on:** live check — since 2026-12-15 (2026-12-16 attempt inconclusive: row not readable read-only; KGI delivered all day)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo --version v0.0.21`
**Intent approved:** operator, 2026-12-15
**Fix commit:** 960e1d5c (tw-stock-demo)
**Intent approval words:** "PC E1, and E2 approved" (2026-12-15)
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Prior art:** none by name (`ls docs/bugs`, 2026-12-14); similarity search not run (not available on this Mac)

## Symptom

First run on the demo VM, 2026-12-14 14:06Z (22:06 Taipei): the writer logs `index-live refused: ValueError` once a minute, in turn with `URLError` (the collector, which is not logged in yet, so that one is expected).

## Cause (proven 2026-12-14)

After the close the page carries `t = 13:33:00` with the final values (read from m4 at 22:08 Taipei: `o 37321.96 h 37811.58 l 36908.37 z 37028.17 y 36814.39`). `parse_page` in `stockdemo/index_live.py` accepts only 09:00:00 to 13:30:00 and raises `page date/time`.
The spec assumed `13:30:00` as the last time; its only sample was taken at 09:20.

## Effect

A day whose end KGI did not deliver is never completed from the page: the row stays `incomplete` and the chart says 連線中斷. A day that KGI delivers in full is not affected.

**Correction after the recording (2026-12-15): a wrong number can be shown.** From 13:30:12 to 13:33:51 the page says
`t 13:30:00` with the value from before the closing auction (2026-12-15: `z 36141.54`). `parse_page` maps `13:30:00` to
`until = CLOSE` (`stockdemo/index_live.py:132`), so a writer whose collector stopped before the close and that reads the
page in that window stores `36141.54` as the day's close with coverage `filled` (`fill`, `:352-358`; `row_values`,
`:420-422`). The real close, `36102.06`, arrives at 13:33:00, but the tail hole is already closed, so `maybe_fill` returns at
`:341-342` and never asks for the page again: the wrong close stays. On 2026-12-15 it was 39.48 points off.

Second, smaller fault: one memory of the last refusal serves both the collector and the page, so when both fail the log gets two lines a minute for ever instead of one line per change.

## Recording (2026-12-15, Taipei)

`rec.py` (in this folder) on m4 read
`https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch=tse_t00.tw&json=1&delay=0` every 15 s from 13:20:00 to
13:49:47: 115 rows, 0 errors, all `d 20261215`; `o 36560.97 h 36694.53 l 35980.87 y 37028.17` never changed.
File: `~/.local/share/k3d-manager/keep/2026-12-14/mis-close/close-20261215.jsonl`.

| Page `t` | First seen | `z` |
|---|---|---|
| 13:18:00 | 13:20:00 | 36028.20 |
| 13:20:00 | 13:20:16 | 36059.19 |
| 13:22:00 | 13:22:06 | 36068.50 |
| 13:24:00 | 13:24:11 | 36084.13 |
| 13:26:00 | 13:26:16 | 36141.54 |
| 13:28:00 | 13:28:06 | 36141.54 |
| 13:30:00 | 13:30:12 (last 13:33:51, 15 rows) | 36141.54 |
| 13:33:00 | 13:34:07 (to 13:49:47, 61 rows) | **36102.06**, never changed |

- The page moves every 2 minutes; `z` is frozen from 13:26 (closing call auction 13:25-13:30).
- The only page time after 13:30:00 is **13:33:00**, and its `z` is the close: it stopped changing at once, and
  2026-12-14's 13:33:00 `z 37028.17` (read 22:08 Taipei) equals 2026-12-15's `y` (previous close).
- The `13:30:00` page is **not** the close.

## Change (tw-stock-demo, branch `v0.0.21`)

### 1. `parse_page` (`stockdemo/index_live.py:108-133`)

- New signature `parse_page(body, today, previous_close, now_seconds)`; `now_seconds` is the writer's clock in seconds
  of the day. `page_data` becomes `page_data(self, now_seconds)` (`:256`) and passes it on (`:263`); `maybe_fill`
  passes its own `now_seconds` (`:344`). No other caller (grep 2026-12-15).
- Accept a page of today's date whose time is from 09:00:00 up to 13:30:00 (as now) **or later than 13:30:00**, but a
  page timed later than 13:30:00 only when `now_seconds > CLOSE`. Otherwise raise `ValueError("page date/time")`.
  Why the clock rule: the writer reads the page from 09:00:35 when the opening tick is missing (`:321-322`), and the
  page has no future-time guard while ticks do (`:287`, `:294-296`); without it, a same-day page timed after 13:30
  read in the morning would become the day's close and stay all day (Fable, simulated).
- `until`: a page time later than 13:30:00 gives `until = CLOSE`; a page time up to and including 13:30:00 gives
  `until = seconds - 60`, so the 13:30:00 page means "up to 13:29:00" and is never the close. Remove the
  `seconds == CLOSE` special case at `:132`.
- Range, distance and size checks are unchanged. `time` stays the page time in seconds.

Checked before review closed (2026-12-15, scratch copy of `v0.0.21` at `e1dafcf`, not committed): with this rule and
the edited `test_stop_at_1315...`, the existing 26 tests pass, and the recorded pages give the `until` values of tests
1-3 and 5. A plain "page time ≤ clock + 30 s" bound for every page instead broke 4 existing tests whose page is one
minute ahead of the clock, so it was not chosen.

### 2. Separate refusal memory (`:151`, `:268-272`)

- `self.refusal` becomes one value per source: `page` (calls at `:265` in `page_data` and `:378` in `maybe_holiday`) and
  `collector` (all other calls: `:471`, `:483`, `:488`).
- `log_refusal(exc, source)`: prints `index-live refused: <Reason>` only when that source's reason changes; the line
  format is unchanged (no reader of it in tests, docs or deploy, grep 2026-12-14).
- A successful state read (`:456`) clears only `collector`; a successful `parse_page` in `page_data` clears only `page`.
- `maybe_holiday` (`:370-383`) does **not** clear `page` on a successful read: it runs before `maybe_fill` each round
  and would bring back one line a minute.

### 3. Unchanged

Stock quotes (`test_live.py`, fixture `twse_mis_20261130.json`, where 13:30:00 is the stocks' real close), the
collector, the SQL, `index_live_load.sh`, the dashboard and the deploy files. Write failures at `:483`/`:488` stay
under `collector` (pre-existing; a separate `writer` source is out of scope).

## Files

| File | Change |
|---|---|
| `stockdemo/index_live.py` | sections 1 and 2 |
| `tests/test_index_live.py` | new tests below; `test_stop_at_1315_stays_incomplete_until_the_close_is_filled` (`:231-262`) changes its two `page_body(CLOSE)` (`:234`, `:254`) to `page_body(seconds(13, 33))` (same assertions) |
| `tests/fixtures/twse_mis_index_close.json` | new, exactly the JSON below |
| `tests/fixtures/README.md` | one row for the new fixture, in the second table after `mis_taiex_20261214.json`: endpoint, host m4, 2026-12-15 13:20-13:50 Taipei every 15 s, first read of each page time; plus the 2026-12-14 13:33:00 page as one hand-noted read |

### Fixture `tests/fixtures/twse_mis_index_close.json`

Built by Claude from the recording (`close-20261215.jsonl`, first read of each page time; `ex`/`ch` are the query's
values). The last page is one hand-noted read of 2026-12-14 at 22:08 Taipei, values as quoted in Cause; its `d` was
not captured and is set from the read date. Tests pass a page to the writer as `json.dumps({"msgArray": page["msgArray"]})`.

```json
{"_source": "TWSE MIS https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch=tse_t00.tw&json=1&delay=0, read on host m4 every 15 s 2026-12-15 13:20:00-13:49:47 Taipei (115 reads, first read of each page time kept, fields d t o h l z y as served, ex and ch from the query); last page read 2026-12-14 22:08 Taipei. See k3d-manager docs/bugs/2026-12-14-tw-stock-live-writer-refuses-the-exchange-page-after-close.md",
 "pages": [
  {"first_seen": "2026-12-15 13:20:00 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:18:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36028.20", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:20:16 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:20:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36059.19", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:22:06 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:22:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36068.50", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:24:11 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:24:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36084.13", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:26:16 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:26:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36141.54", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:28:06 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:28:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36141.54", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:30:12 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:30:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36141.54", "y": "37028.17"}]},
  {"first_seen": "2026-12-15 13:34:07 Taipei", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261215", "t": "13:33:00", "o": "36560.97", "h": "36694.53", "l": "35980.87", "z": "36102.06", "y": "37028.17"}]},
  {"first_seen": "2026-12-14 22:08 Taipei (one hand-noted read; d not captured, set from the read date)", "msgArray": [{"ex": "tse", "ch": "tse_t00.tw", "d": "20261214", "t": "13:33:00", "o": "37321.96", "h": "37811.58", "l": "36908.37", "z": "37028.17", "y": "36814.39"}]}
 ]}
```

## Contract readers

`parse_page` is called only at `stockdemo/index_live.py:263`, `page_data` only at `:344`; `log_refusal` and
`self.refusal` only inside `index_live.py` (`:151`, `:265-272`, `:378`, `:456`, `:471`, `:483`, `:488`). The deploy
builds the ConfigMap from the file (`deploy/demo-host/app/kustomization.yaml:31-33`, mounted at
`deploy/demo-host/app/index-live.yaml:47`): the change reaches the VM only on the operator's redeploy.

## Tests (new, `tests/test_index_live.py`, pages from the fixture)

Writers for 2026-12-15 use `make_writer(..., day=dt.date(2026, 12, 15))` (default `DAY` is 2026-12-14, `:14`, `:115`).

1. `test_recorded_pages_before_and_at_1330_are_not_the_close`: `parse_page` with clock 13:40: 13:28:00 gives `until`
   13:27:00; 13:30:00 gives `until` 13:29:00, not `CLOSE`.
2. `test_recorded_1333_page_is_the_close`: clock 13:40, the 2026-12-15 13:33:00 page gives `until == CLOSE`, `last`
   3610206 (36102.06); the 2026-12-14 13:33:00 page on 2026-12-14 with clock 22:00 gives `until == CLOSE`, `last`
   3702817.
3. `test_page_after_close_from_another_day_or_before_open_is_refused`: the 2026-12-14 13:33:00 page on 2026-12-15
   raises `page date/time`; a same-day page timed `08:59:59` raises `page date/time` (guards the 09:00:00 bound).
4. `test_1330_page_then_1333_page_gives_the_real_close`, two cases, clock 13:30:31 on 2026-12-15:
   - with ticks ending 13:20: the page source returns the recorded 13:30:00 page; the row stays `incomplete`; advance
     60 s monotonic (`:236-237`) and the clock, the source returns the 13:33:00 page: `last` 36102.06, `last_time`
     13:30:00, coverage `filled`;
   - with no ticks (the live situation, `row_values` `:396-406`): after the 13:30:00 page there is no `row.csv` and
     `writer.fill is None`; after the 13:33:00 page, `last` 36102.06, coverage `filled`.
5. `test_after_close_page_read_before_the_close_is_refused`: clock 09:02 on 2026-12-15, opening tick missing, page
   source returns the 2026-12-15 13:33:00 page: an `index-live refused: ValueError` line is printed and
   `writer.fill is None`.
6. `test_refusals_are_remembered_per_source`: no ticks, clock 22:06 on the day, `state_fetch` raises `URLError`, the
   page is a same-day page timed `08:59:00` (refused `ValueError`); each minute is `advance_monotonic(60)` plus two
   `ingest()` calls with `wait_page`.
   - 3 minutes: exactly 2 `index-live refused:` lines (today's code prints 7; Fable, simulated).
   - The page "recovers" with a valid same-day page timed ≤ 13:30:00 (parses, clears `page`, leaves the hole open),
     then fails again with the 08:59:00 page: exactly 1 more line.
   - The collector recovers (valid `state_body`) while the page keeps failing: 0 more lines; then the collector fails
     again with `URLError`: exactly 1 more line (proves `:456` clears only `collector`).

## What NOT to do

- Do not accept a page of another date, and do not change the 09:00:00 lower bound.
- Do not hard-code 13:33:00: any page time after 13:30:00 is the close, once the clock is past 13:30:00.
- Do not use a "page time ≤ clock + slack" bound for all pages (breaks 4 existing tests with no safety gain).
- Do not clear `page` refusal memory in `maybe_holiday`.
- Do not change stock-quote parsing or `twse_mis_20261130.json`; do not edit the fixture JSON above.
- Do not deploy; the operator redeploys.

## Acceptance

```yaml
must:
  - id: PC-1
    text: A same-day page timed after 13:30:00, read after 13:30:00, is accepted and its last value becomes the day's close.
  - id: PC-2
    text: A writer that first reads the 13:30:00 page and then the 13:33:00 page ends with the 13:33:00 close, with and without collector ticks.
  - id: PC-3
    text: Collector and page refusals are each logged once per change of reason.
must_not:
  - id: PC-N1
    text: The 13:30:00 page is taken as the day's close.
  - id: PC-N2
    text: A page timed after 13:30:00 and read after 13:30:00 is refused.
  - id: PC-N3
    text: Alternating collector and page failures print a refusal line every minute.
  - id: PC-N4
    text: A page timed after 13:30:00 is used while the writer's clock is at or before 13:30:00.
evidence:
  - id: PC-E1
    proves: [PC-1, PC-2, PC-3, PC-N1, PC-N2, PC-N3, PC-N4]
    kind: offline
    intent: With the exchange's real pages recorded on 2026-12-15 (and one page read by hand on 2026-12-14), the writer takes the close from the 13:33 page, never from the 13:30 page or from an after-close page read in the morning, and logs each kind of failure once instead of every minute.
    command: pytest tests/test_index_live.py
  - id: PC-E2
    proves: [PC-1]
    kind: live
    intent: After the operator redeploys, on a trading day when the KGI feed ends before 13:30, the demo's TAIEX row shows the exchange's official close after 13:37 Taipei and the chart no longer says 連線中斷 for that day.
    command: operator or Claude, after redeploy, after 13:37 Taipei read the day's index_live row (last, and coverage filled) and the writer log on the VM; compare last with the exchange page's 13:33:00 z. If the writer pod ran from before 13:30 that day and the log shows it read the 13:30:00 page, note it as live support for PC-2.
interface:
  - stockdemo/index_live.py parse_page
  - stockdemo/index_live.py Writer.page_data
  - stockdemo/index_live.py Writer.log_refusal
```

## Reviews (2026-12-15, blind)

- **Neon** (`gemini-4-neon-medium`, dispatch `review-tw-post-close-neon`): NOT READY. BLOCKING fixture not buildable
  (fixed: JSON inline, README row); SHOULD test 6 collector-recovery step, 08:59:59 lower-bound test, PC-E2 overclaim
  (all fixed); NIT `maybe_holiday` clearing (fixed: must not clear), README (fixed). Neon judged no upper bound fine.
- **Fable**: READY WITH FIXES. SHOULD-1 after-close page read in the morning becomes the close (fixed: clock rule,
  test 5, PC-N4; narrowed from Fable's `clock + 30` because that broke 4 existing tests); SHOULD-2 fixture (fixed);
  SHOULD-3 test 6 setup (fixed, Fable's setup); SHOULD-4 no-ticks path (fixed, test 4 second case); NITs: mechanism
  `:341-342` (fixed), PC-E2 timing and pod uptime (fixed), header (fixed), test 4 day and advance (fixed), write
  failures as `collector` (left, pre-existing).
- Open after review, not in scope: a KGI collector tick at 13:30:00 replaces a page close (`:420`; Fable, simulated).
  The exchange's own 5-second file carries the close at 13:30:00 (`taiex_5s_20261211.json`), so KGI's 13:30:00 tick is
  likely the close, but it is unproven: record KGI's ticks around the close on the first live day.

## Live check attempt, 2026-12-16 13:37-13:40 Taipei (Claude, read-only) — inconclusive

Host kgi-vm (`mikeai`), `ssh -o BatchMode=yes`, deployer kubeconfig, nothing changed on the VM.

- **Deployed code is the fix:** pod `stock-demo-index-live-5bd7cffcbd-pjs5q` (started 2026-12-15 12:22Z) mounts ConfigMap
  `stock-demo-index-live-app-ffdd7tg9t4`; its `index_live.py` sha256 starts `e6c8eec1adf3b603`, equal to `960e1d5c`. The
  older ConfigMap `…-5d5d766k92` hashes to the pre-fix file (`1e162a8e7a76ee36`).
- **Writer log, last 6 h:** only `collector state: connecting` (00:45:00Z) and `collector state: live` (00:45:02Z); no
  `index-live refused` line after the close.
- **Exchange page** (read from m4 at 13:38:34 Taipei): `d 20261216 t 13:33:00 o 35875.92 h 36947.41 l 34847.88
  z 36866.52 y 36102.06` (`y` equals the 2026-12-15 close 36102.06 recorded in the fixture).
- **Not read: today's `index_live` row.** The deployer account cannot `exec` into `stock-demo-pg-0` (`pods/exec`
  forbidden, correct least privilege), and Grafana is not reachable from the VM shell, with anonymous access off
  (`deploy/demo-host/app/grafana.yaml:43`). No credential was looked for.
- **E2's condition was probably not met:** the collector stayed `live` from 08:45 Taipei with no later state change, so
  KGI likely delivered the whole day and the page-fill path was not needed.

Still owed: the row's `last` and `coverage` compared with `36866.52` (operator in Grafana, or a read-only role), and a
day on which KGI's feed ends before 13:30 for the fill path itself.

## Live check attempt — 2026-12-17 (Claude, read-only)

- **Writer log** (kgi-vm, `kubectl --kubeconfig $HOME/.kube/config -n stock-demo logs deploy/stock-demo-index-live
  --all-containers --timestamps --since=9h`, read 2026-12-17 05:38Z): one line only,
  `2026-12-17T00:45:01Z collector state: live`. No state change and no `index-live refused` line through 05:38Z, so
  the KGI feed did not end before 13:30 Taipei (05:30Z).
- **Exchange page** (m4, 2026-12-17 05:38:15Z): `d 20261217`, `t 13:33:00`, `o 37487.85`, `h 38411.45`,
  `l 37487.85`, `z 38267.23`, `y 36866.52`.
- **Result: still inconclusive.** The after-close page path only runs when KGI's feed stops before 13:30, which did not
  happen. Not live-verified. Today's numbers also feed
  `docs/bugs/2026-12-17-tw-stock-live-writer-close-is-kgi-1330-tick-not-official-close.md` (official close 38267.23).
- **Corroborated** (scheduled PC-E2 read, a second Claude session, read-only, 2026-12-17 13:38-13:39 Taipei):
  per-container logs of pod `stock-demo-index-live-5bd7cffcbd-pjs5q` (2/2, 0 restarts, up 41h) since 05:30Z:
  `build` 0 lines (last `00:45:01Z collector state: live`; whole day grep for refus/state/error: that line only),
  `load` 0 lines (last line 2026-12-15 `index-live loader waiting for database`). Exchange page fetched **from the VM**
  (the writer's own vantage point) at 13:38:49 Taipei: `rtcode 0000`, `t 13:33:00`, `z 38267.23`, `h 38411.45`,
  `l 37487.85` — same as the m4 fetch. For comparison, 2026-12-16's `collector state: off` came at 05:40Z, after
  this read. The stored `index_live` row was not read (operator Grafana or sudo read still owed); PC-E2 not passed.
