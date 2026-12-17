# tw-stock-demo: the live writer saves KGI's 13:30:00 tick as the day's close, not the official closing-auction close

**Status:** OPEN — fix spec rev 1, intents approved; Neon spec review next, then dispatch when a slot frees
**Priority:** P2 (proposed; the customer sets tw-stock priority once a contract is signed — operator 2026-12-17) — wrong saved close, no viewer sees it yet; blocks child K
**Introduced by:** tw-stock-demo `e1dafcf7` (v0.0.21 child J, index live writer); kept by `960e1d5c` (PC fix)
**Should have been caught by:** spec (child J assumed KGI's 13:30:00 tick is the close; Fable flagged it as unproven in the PC fix review)
**Introducing change reviewed:** yes (both)
**Waiting on:** dispatch — since 2026-12-16
**Prior art:** `docs/bugs/2026-12-14-tw-stock-live-writer-refuses-the-exchange-page-after-close.md` (identifier grep, pass 2) — read, different root cause (that bug: the writer refused the exchange page after the close; its "Open after review" item is this question, now answered); similarity pass 3 (hub job 5ecf202e): same doc top at 0.767, no other bug doc

## What happened

On kgi-vm, 2026-12-17 09:13 Taipei, the operator ran a read-only query in `stock-demo-pg-0`
(`psql -U stockdemo -d stockdemo`, two `SELECT`s on `index_live` and `index_live_status`):

| 2026-12-16 | open | high | low | close | close time | coverage |
|---|---|---|---|---|---|---|
| `index_live` (our writer) | 35875.92 | 36947.41 | 34847.88 | **36873.06** | 13:30:00 | `full` |
| Exchange page `t 13:33:00` (read by Claude from m4, 2026-12-16 13:38:34 Taipei) | 35875.92 | 36947.41 | 34847.88 | **36866.52** (`z`) | — | — |
| Demo Grafana daily table, row 12/16 (operator screenshot, 2026-12-17) | | | | **36866.52** | | |

Open, high and low match; the close is 6.54 points off, and the row is marked `full`, so nothing flags it.
The writer keeps its own last KGI tick when the feed covers the session (`stockdemo/index_live.py:413-429`; `CLOSE` =
13:30:00 at `:22`) and uses the page only to fill a short feed (`:422`). KGI's 13:30:00 tick is the last continuous
trade value; the official close is the closing-auction result the exchange publishes on the 13:33:00 page (see the page
table in the PC bug doc: `z` changes from 36141.54 on the 13:30:00 page to the close 36102.06 on the 13:33:00 page,
2026-12-15).

- Fails child J's live acceptance IL-E2 ("compare our saved day with the exchange's official numbers") for 2026-12-16.
- Today's row is live and fresh, which proves child I's KC-E3: 2026-12-17 last 38066.21 at 09:12:45, status `live`,
  `updated_at` 01:12:49Z.

**Impact now:** none visible. No panel reads `index_live` yet (child J spec, line 100: reader is child K's dashboard), and
`index_live_display` (`sql/index_live.sql:34`) reports `closed` once `index_bar` has the date. **After child K:** the
day's candle would show the wrong close from 13:30 until the daily job loads the official bar. **Child K should not be
dispatched on top of this.**

## Decisions

- **Fix now, before child K** (operator, 2026-12-17: "fix this now, before child K: yes please"). K is not dispatched
  until this lands.
- **Close source — always the official close** (operator, 2026-12-17, answer "Always official (Recommended)"): after
  13:30 the writer reads the exchange page until a page timed after 13:30:00 appears and takes its close, also on a day
  when KGI's feed is complete.
- **Open, for the customer** (operator, 2026-12-17: "I think these questions belongs to my friend. so prep chinese
  questions and I will send to him. also once conract sign (if any), then the bug priority will determind by my friend
  as he hires us to work for him"):
  - Q2: show the note 「部分資料由證交所公開資訊補上」 when only the close came from the exchange?
  - Q3: what the row and chart say between 13:30 and the official close's arrival.
  - The fix spec is written after these answers.
- **Customer answers (friend, via operator, 2026-12-16 18:03 PST, LINE, verbatim: 「1.第一個 2.第二個」)** to the two
  questions sent at 17:21 PST (問題 1 / 問題 2, options (a)/(b), recommended choice marked 建議):
  - 問題 1 → (a) 不顯示: no 「部分資料由證交所公開資訊補上」 note when only the close comes from the exchange; the note
    appears only when data is really missing (as recommended).
  - 問題 2 → (b): between 13:30 and the official close's arrival, show KGI's 13:30 price as the close with **no note**,
    then update to the official close when it arrives (not the recommended (a), which showed 「今日資料不完整」).
  - Still open for the spec (ask the friend, not guessed): with (b), if the exchange page never gives a page timed
    after 13:30:00 that day, the KGI price stays as the close with no note. How long to keep trying, and whether a
    note appears after that.

## Fix spec (rev 1, 2026-12-16, Claude)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --repo tw-stock-demo` · **Release:** tw-stock-demo v0.0.21 (bug fix; before child K)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (OC-E1 and OC-E2 as written below, sent in chat verbatim)

### Decisions this spec follows (recorded verbatim above)

- Q1 (operator): the saved close is always the exchange's official close.
- 問題 1 → (a): the official close alone never adds the 「部分資料由證交所公開資訊補上」 note; `coverage` is `filled` only when
  a hole in KGI's feed was filled from the exchange page.
- 問題 2 → (b): from 13:30:30 until the official close arrives, the row shows KGI's 13:30 tick as `last` with no note
  (`coverage` stays `full`), then switches to the official close. Fallback, read from the same answer ("update when the
  official close arrives"): keep asking the exchange page every 60 s for the rest of the day; never add a note for a late
  official close.

### Facts (tw-stock-demo `960e1d5c`, read 2026-12-16 on m4)

| # | Fact |
|---|---|
| F1 | `maybe_fill` asks the exchange page only when a hole ended and is not closed (`stockdemo/index_live.py:339-345`); on a day KGI's feed has every tick to 13:30:00, `holes()` returns none after `SESSION_END` (`:330-332`), so the page is never asked and `last` stays KGI's 13:30:00 tick (12-16: 36873.06 against the official 36866.52). |
| F2 | `parse_page` already accepts only a same-day page timed after 13:30:00 as the close (`until == CLOSE`), and only once the writer's clock is past 13:30:00 (`:123-125,133`). |
| F3 | `row_values` swaps in the page's `last` only when KGI's own last tick is before 13:30:00 (`:418-420`). |
| F4 | `coverage` is `filled` whenever any of open/high/low/last differs from KGI's own values (`:426-428`); with F3 changed, every day would become `filled`. |
| F5 | `request_page` throttles to one request per 60 s (600 s on a holiday) (`:233-238`). `CLOSE` = 13:30:00, `SESSION_END` = 13:30:30 (`:22-23`). |
| F6 | Readers of `coverage`: `sql/index_live.sql:9` (CHECK `full`/`filled`/`incomplete`, unchanged); child K spec `docs/plans/tw-stock-demo-v0.0.21-child-k-live-kline-dashboard.md:50` (`filled` → note, `incomplete` → 「今日資料不完整」); `tests/test_sql.py:1070` (header only). No reader of `last` other than child K. |

### Change (`stockdemo/index_live.py` only)

1. `maybe_fill`: after `SESSION_END`, while `self.fill` is None or `self.fill["until"] != CLOSE`, ask the page (through
   `request_page`, so the 60 s throttle holds) even when there is no hole, and accept a page whose `until == CLOSE` as
   the fill even when it closes no hole. Before `SESSION_END`, behaviour is unchanged (no page asks on a complete feed).
   Once a fill with `until == CLOSE` exists, no more page asks that day.
2. `row_values`: after `SESSION_END`, when `self.fill["until"] == CLOSE`, `last` = the page's `last` and `last_time` =
   `CLOSE`, whatever KGI's last tick time; high and low include the official close (max/min with it).
3. `coverage`: `incomplete` if any hole is not closed; else `filled` if any hole existed (all closed by the page); else
   `full`. A difference caused only by the official close (last, and high/low widened by it) does not make `filled`.

### What NOT to do

- Do not change `parse_page`'s acceptance rules, the page URL, the 60 s throttle, the SQL table or its CHECK.
- Do not add a note, a new `coverage` value or a time limit for a late official close (問題 2 (b)).
- Do not edit `CHANGELOG.md` (held by dispatch `child-m-deploy-key-luna`; Claude adds the line at land).
- Do not touch the collector, the KGI parsing or any other file.

### Files

| File | Change |
|---|---|
| `stockdemo/index_live.py` | Change 1-3 |
| `tests/test_index_live.py` | new tests 1-7; existing tests that asserted `filled` for an official-close-only difference are updated, each named in the worker's report |

### Contract readers

| Contract | Readers and writers | What changes |
|---|---|---|
| `index_live.last` / `last_time` after 13:30:30 | writer: `Writer.row_values`; reader: child K (not yet built) | `last` = official close once it arrives (any day), not only after a hole |
| `index_live.coverage` | writer: `Writer.row_values`; readers: `sql/index_live.sql:9` (CHECK unchanged), child K spec `:50` (note mapping), `tests/test_sql.py:1070` | same three values; `filled` now means "a hole was filled", never "the official close differed" |

### Tests (each by this name, `tests/test_index_live.py`; fixtures from the 2026-12-15 recording and 12-16 values)

1. `test_complete_feed_takes_the_official_close` — KGI ticks 09:00:05..13:30:00 with no hole, last 36873.06; page 13:33:00 z 36866.52 read at 13:34 → `last` 36866.52, `last_time` 13:30:00, `coverage` `full`. Red on pre-fix (last stays 36873.06).
2. `test_kgi_tick_shown_until_the_official_close_arrives` — same feed, at 13:31 the page is still 13:30:00 (refused as the close) → `last` 36873.06, `coverage` `full` (no `incomplete`). Invariant for 問題 2 (b), green on pre-fix too; named as such.
3. `test_official_close_keeps_being_asked_after_failures` — complete feed, page fetch raises at 13:31, 13:32, 13:33, then a 13:33:00 page at 14:40 → page asked once per 60 s throughout, row updates at 14:40 to the official close, still `full`. Red on pre-fix (never asked).
4. `test_no_page_asks_after_the_official_close` — after the 13:33 page is taken, a further hour of `ingest` makes no page request. Red on a mutant that keeps asking.
5. `test_official_close_widens_high_and_low` — official close below KGI's low → `low` = official close, `coverage` `full`.
6. `test_hole_day_is_still_filled` — positive control: a 10:00-10:05 hole closed by the page → `filled`; an unclosed hole → `incomplete`.
7. `test_complete_feed_before_the_close_asks_no_page` — complete feed at 11:00 and 13:30:10 → no page request (unchanged behaviour; invariant, named as such).

### Acceptance

```yaml
must:
  - id: OC-1
    text: After the session, today's saved close is the exchange's official close, also on a day KGI's feed is complete.
  - id: OC-2
    text: Until the official close arrives, the row shows KGI's 13:30 price with no note, and it updates by itself when the official close arrives, however late.
must_not:
  - id: OC-N1
    text: KGI's 13:30 tick stays as the close after the official close is available.   # tests 1, 3; mutants: no page ask without a hole; row_values keeps the own_last_time < CLOSE condition
  - id: OC-N2
    text: The note appears because only the official close differed from KGI.   # tests 1, 5 (+ control 6); mutant: coverage from "differs" as today
  - id: OC-N3
    text: The writer stops asking for the official close after failures, or keeps asking after it has it.   # tests 3, 4; mutants: give up after first refusal; no stop once until == CLOSE
evidence:
  - id: OC-E1
    proves: [OC-1, OC-2, OC-N1, OC-N2, OC-N3]
    kind: offline
    intent: "On my Mac, Claude shows that with KGI's full-day data the saved close becomes the exchange's official close, that no note is added for it, and that the writer keeps asking until the official close arrives."
    command: by Claude on m4 - pytest tests/test_index_live.py tests/test_sql.py (tw-stock-demo), pre-fix red, the named mutants
  - id: OC-E2
    proves: [OC-1, OC-2]
    kind: live
    intent: "On the first trading day after the update, after 13:34 Taipei, the saved TAIEX row on the friend's VM shows the same close as the exchange's official close, with no note."
    command: operator reads the index_live row (Grafana or sudo psql on kgi-vm) after 13:34 Taipei and compares last with the exchange MIS page z at 13:33:00; Claude reads the writer log read-only
interface:
  - stockdemo/index_live.py Writer.maybe_fill / Writer.row_values
  - index_live.coverage values full / filled / incomplete (meaning of filled narrowed)
```

## Fix options (for triage)

1. After 13:30, read the exchange page until a page timed after 13:30:00 appears (the 13:33:00 page), and always take its
   `z` as `last` (coverage `filled` when it differs from the KGI tick). The PC fix already parses that page.
2. Keep the KGI tick but mark the day provisional until the official bar arrives, and have K draw the official bar only.
3. Record KGI's ticks between 13:25 and 13:35 on one live day first, to see whether KGI sends the auction close at all
   (Fable's suggestion).
