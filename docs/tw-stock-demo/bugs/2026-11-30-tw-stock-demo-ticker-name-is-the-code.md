# tw-stock-demo: ticker table stores the stock code as its name

**Status:** OPEN
**Priority:** P3
**Introduced by:** tw-stock-demo M1 (`tsd-m1-app`)
**Should have been caught by:** spec
**Introducing change reviewed:** no
**Waiting on:** dispatch — since 2026-11-30 (folded into `2026-11-30-tw-stock-demo-pr1-argon-review-fixes.md`)
**Prior art:** not run (new OOB project, no earlier bug docs)

## Symptom

Exporting the captured fixtures and loading them into the pinned `postgres:17-alpine` (Claude, m4, 2026-11-30) gives
`ticker` rows `2330|2330|tse`, `0050|0050|tse`, …: the name column holds the code. `stockdemo/export.py:29`
`_ticker_rows()` builds `name=c` from the configured ticker list, although `STOCK_DAY_ALL` (`Name`) and the TPEx daily
close carry the real names.

## Impact

Cosmetic. The dashboard variable and panels key on `code`, so nothing breaks; names would only matter for a label.

## Fix shape

`export daily` takes names from `STOCK_DAY_ALL` / TPEx (trimmed). `export backfill` has no name source, so its ticker
upsert must not overwrite an existing real name with the code (for example, `load.sql` keeps the old name when the new
one equals the code, or backfill writes no `tickers.csv`). Add a test with the fixture: 2330's name equals the fixture's
trimmed `Name`.
