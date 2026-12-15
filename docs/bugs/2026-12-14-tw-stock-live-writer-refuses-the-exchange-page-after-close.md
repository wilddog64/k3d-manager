# tw-stock-demo: the live writer refuses the exchange's page after the close

**Status:** OPEN — recording done 2026-12-15 Taipei; fix spec written, waiting for Neon review and operator intents
**Priority:** P2
**Introduced by:** e1dafcf7 (tw-stock-demo)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (both, the spec)
**Waiting on:** operator decision — since 2026-12-14
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo --version v0.0.21`
**Intent approved:** pending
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
`:420-422`). The real close, `36102.06`, arrives at 13:33:00, and `page["until"] <= existing_until` (`:348`) then ignores
it, so the wrong close stays. On 2026-12-15 it was 39.48 points off.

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

### 1. `parse_page` (`stockdemo/index_live.py:110-133`)

- Accept a page of today's date whose time is from 09:00:00 to 13:30:00 (as now) **or later than 13:30:00**.
- `until`: a page time after 13:30:00 gives `until = CLOSE` (the close); a page time up to and including 13:30:00 gives
  `until = seconds - 60`, so the 13:30:00 page means "up to 13:29:00" and never the close. Remove the
  `seconds == CLOSE` special case at `:132`.
- Range, distance and size checks are unchanged. `time` stays the page time in seconds.

### 2. Separate refusal memory (`:151`, `:268-272`)

- `self.refusal` becomes one value per source: `page` (calls at `:265` in `page_data` and `:378` in `maybe_holiday`) and
  `collector` (all other calls: `:471`, `:483`, `:488`).
- `log_refusal(exc, source)`: prints `index-live refused: <Reason>` only when that source's reason changes; the line
  format is unchanged (no reader of it in tests, docs or deploy, grep 2026-12-14).
- A successful state read (`:456`) clears only `collector`; a successful `parse_page` in `page_data` clears only `page`.

### 3. Unchanged

Stock quotes (`test_live.py`, fixture `twse_mis_20261130.json`, where 13:30:00 is the stocks' real close), the
collector, the SQL, `index_live_load.sh`, the dashboard and the deploy files.

## Files

| File | Change |
|---|---|
| `stockdemo/index_live.py` | sections 1 and 2 |
| `tests/test_index_live.py` | new tests below; `test_stop_at_1315_stays_incomplete_until_the_close_is_filled` (`:231-262`) changes its two `page_body(CLOSE)` pages to `page_body(seconds(13, 33))` (same assertions) |
| `tests/fixtures/twse_mis_index_close.json` | new: the 8 distinct recorded pages of 2026-12-15 and the 13:33:00 page of 2026-12-14, each as the exchange's `msgArray` row, with a `_source` key naming host m4, the URL, the dates and this doc |

## Contract readers

`parse_page` is called only at `stockdemo/index_live.py:263`; `log_refusal` and `self.refusal` only inside
`index_live.py` (`:151`, `:265-272`, `:378`, `:456`, `:471`, `:483`, `:488`). The deploy mounts `index_live.py` from
a ConfigMap (`deploy/demo-host/app/index-live.yaml:47`): the change reaches the VM only on the operator's redeploy.

## Tests (new, `tests/test_index_live.py`, from the fixture)

1. `test_recorded_pages_before_and_at_1330_are_not_the_close`: 13:28:00 gives `until` 13:27:00; 13:30:00 gives
   `until` 13:29:00, not `CLOSE`.
2. `test_recorded_1333_page_is_the_close`: the 2026-12-15 13:33:00 page gives `until == CLOSE`, `last` 36102.06; the
   2026-12-14 13:33:00 page (`o 37321.96 h 37811.58 l 36908.37 z 37028.17 y 36814.39`) gives `until == CLOSE`, `last`
   37028.17.
3. `test_page_after_close_from_another_day_is_refused`: the 2026-12-14 13:33:00 page on 2026-12-15 raises `page date/time`.
4. `test_1330_page_then_1333_page_gives_the_real_close`: day 2026-12-15, collector ticks end 13:20, clock past 13:30:30;
   page source returns the recorded 13:30:00 page, then the 13:33:00 page; after the first, the row stays `incomplete`;
   after the second, `last` 36102.06, `last_time` 13:30:00, coverage `filled`.
5. `test_refusals_are_remembered_per_source`: collector fails with `URLError` and the page with `ValueError` every
   minute for 3 minutes: exactly 2 `index-live refused:` lines; then the page recovers and fails again with
   `ValueError`: one more line.

## What NOT to do

- Do not accept a page of another date, and do not change the 09:00:00 lower bound.
- Do not hard-code 13:33:00: any page time after 13:30:00 is the close.
- Do not change stock-quote parsing or `twse_mis_20261130.json`.
- Do not deploy; the operator redeploys.

## Acceptance

```yaml
must:
  - id: PC-1
    text: A same-day page timed after 13:30:00 is accepted and its last value becomes the day's close.
  - id: PC-2
    text: A writer that first reads the 13:30:00 page and then the 13:33:00 page ends with the 13:33:00 close.
  - id: PC-3
    text: Collector and page refusals are each logged once per change of reason.
must_not:
  - id: PC-N1
    text: The 13:30:00 page is taken as the day's close.
  - id: PC-N2
    text: A page timed after 13:30:00 is refused.
  - id: PC-N3
    text: Alternating collector and page failures print a refusal line every minute.
evidence:
  - id: PC-E1
    proves: [PC-1, PC-2, PC-3, PC-N1, PC-N2, PC-N3]
    kind: offline
    intent: With the exchange's real pages recorded on 2026-12-14 and 2026-12-15, the writer takes the close from the 13:33 page, never from the 13:30 page, and logs each kind of failure once instead of every minute.
    command: pytest tests/test_index_live.py
  - id: PC-E2
    proves: [PC-1, PC-2]
    kind: live
    intent: After the operator redeploys, on a trading day when the KGI feed ends before 13:30, the demo's TAIEX row shows the exchange's official close after 13:34 Taipei and the chart no longer says 連線中斷 for that day.
    command: operator or Claude, after redeploy, read the day's index_live row and the writer log on the VM after 13:34 Taipei; compare last with the exchange page's 13:33:00 z
interface:
  - stockdemo/index_live.py parse_page
  - stockdemo/index_live.py Writer.log_refusal
```

## Open point for review

Upper bound on the page time: the spec accepts any same-day time after 13:30:00. Recorded: 13:33:00 from 13:34:07 to
at least 22:08 Taipei (2026-12-14). No later time was seen. If the exchange ever posted a later page with another `z`,
it would not replace the close: once a fill has `until == CLOSE`, `:348` ignores every later page, so the first
after-close page wins.
