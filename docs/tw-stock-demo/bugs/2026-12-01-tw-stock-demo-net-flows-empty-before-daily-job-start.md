# tw-stock-demo: Institutional net flows panel is empty for most of the default 6-month range

**Status:** OPEN — the v0.0.6 panel note is live (flows panel description, hub 2026-12-01); the real fix (T86 backfill) is carried to tw-stock-demo v0.1.0
**Priority:** P3 (proposed; Argon classifies)
**Classified:** P3 (note: Waiting on `dispatch` applies only to the v0.1.0 backfill) by Fable (claude-fable, blind; agy unusable: login keychain locked), 2026-12-01
**Introduced by:** tw-stock-demo v0.0.1 (`backfill()` writes an empty flows.csv by design); made visible by v0.0.5b (`1b0082b`, 11-month bar backfill fills the other panels across the range)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Fable)
**Waiting on:** dispatch — since 2026-12-01
**Triage:** v0.0.6 dispatch A adds a panel-description note that flows start with the daily job; real T86 backfill carry → tw-stock-demo v0.1.0 — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6` (note), `v0.1.0` (backfill)
**Prior art:** none above threshold (ls of docs/tw-stock-demo/bugs/, grep "flow") — none

## What happened

Operator screenshot of https://grafana.3ai-talk.org/d/tw-stock-demo (2330, Last 6 months), 2026-12-01 after the v0.0.5
hub-deploy (tw-stock-demo `de51e5c`): K-line, MA lines and Volume span 06/03..11/30, but Institutional net flows has
series only from about 11/10, drawn as a vertical jump from nothing to the first value, with the rest of the range blank.

Cause (read, tw-stock-demo `de51e5c`): `stockdemo/export.py:81` — `backfill()` writes `flows.csv` with no rows; only
`daily()` (`:48-55`) fetches TWSE T86, so flows exist only from the first daily CronJob run. The backfill Job log on the
hub shows `COPY 0` for the flows and valuation tables (2026-12-01 ~23:20Z).

## Fix options (for triage)

- Backfill T86 per trading day for the bar range (one TWSE call per day: ~200 calls for 11 months at the loader's
  pacing; TWSE rate limits and the 0.0.5c single-attempt rule apply; OTC 6488 has no T86, FinMind has an equivalent).
- Or limit the panel's query/time range to the dates flows exist and say so in the panel description.
- Or document the gap only.

## Observation 2026-12-02 (after v0.0.8 hub-deploy)

Hub, 2026-12-02 ~14:30Z, read-only psql in `stock-demo-pg-0`, after the v0.0.8 promote (`deploy/hub` 015413c7, app on
tw-stock-demo `c3c07968`): `SELECT code, count(*), min(trade_date), max(trade_date) FROM inst_flow GROUP BY 1` returns
one row each for 0050, 2317, 2330, 2454, all `2026-11-30`; none for the six other v0.0.8 default codes. Two daily runs
completed before the promote (12-01 and 12-02 07:30Z, pods `stock-demo-daily-29935170`, `-29936610`, both Completed),
yet only one trade date is present. Not diagnosed: either a daily run's flows insert is skipped or replaced, or the
backfill hook's table recreate drops daily rows. Operator screenshot the same day shows the panel as flat step lines
from about 10/01. Check after the 12-03 07:30Z daily run (first v0.0.8 daily) whether a second date appears.
