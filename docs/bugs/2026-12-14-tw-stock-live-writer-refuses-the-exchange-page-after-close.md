# tw-stock-demo: the live writer refuses the exchange's page after the close

**Status:** OPEN — cause proven on the VM and with our parser; the fix waits for tonight's recording of the page around the close
**Priority:** P2
**Introduced by:** e1dafcf7 (tw-stock-demo)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (both, the spec)
**Waiting on:** investigation — since 2026-12-14
**Repo / branch:** `wilddog64/tw-stock-demo`, `v0.0.21`
**Prior art:** none by name (`ls docs/bugs`, 2026-12-14); similarity search not run (not available on this Mac)

## Symptom

First run on the demo VM, 2026-12-14 14:06Z (22:06 Taipei): the writer logs `index-live refused: ValueError` once a minute, in turn with `URLError` (the collector, which is not logged in yet, so that one is expected).

## Cause (proven 2026-12-14)

After the close the page carries `t = 13:33:00` with the final values (read from m4 at 22:08 Taipei: `o 37321.96 h 37811.58 l 36908.37 z 37028.17 y 36814.39`). `parse_page` in `stockdemo/index_live.py` accepts only 09:00:00 to 13:30:00 and raises `page date/time`.
The spec assumed `13:30:00` as the last time; its only sample was taken at 09:20.

## Effect

A day whose end KGI did not deliver is never completed from the page: the row stays `incomplete` and the chart says 連線中斷. No wrong number is shown. A day that KGI delivers in full is not affected.

Second, smaller fault: one memory of the last refusal serves both the collector and the page, so when both fail the log gets two lines a minute for ever instead of one line per change.

## Fix (to be completed after the recording)

1. Accept the page's times after the close as `until = 13:30:00`. Open point: from which time on `z` is the final value. A recording of the page every 15 s from 13:20 to 13:50 Taipei on 2026-12-15 settles it; until then no guess.
2. Keep the last refusal reason for the collector and for the page apart.
3. Tests with the recorded answers, among them the 13:33:00 page of 2026-12-14.
