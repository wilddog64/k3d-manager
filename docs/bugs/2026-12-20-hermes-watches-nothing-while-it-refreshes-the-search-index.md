# Hermes writes no reading for several minutes, probably while it refreshes the search index

**Status:** OPEN
**Priority:** P3 (proposed; nothing is lost, but a fault on the hub is seen late)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Delays sensor readings during occasional search-index refreshes without losing data or breaking monitoring."
**Severity:** Low
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-20
**Prior art:** exact slug and file names read: `docs/bugs/2026-10-04-hermes-index-refresh-ignores-a-rebuilt-store.md`, `docs/bugs/2026-10-09-hermes-index-paused-until-never-clears.md` — same step, other faults (find-similar-docs has no credential on m4)

## Observed

m5, read by the operator, PST, 2026-12-20. Hermes starts every 300 s. Its log was last written at 09:46:14 when it was read at 09:52, 09:54 and no newer reading showed;
at 09:54 its process was running. At 10:13 the newest line was from 10:11:15. Whether other lines came between 09:54 and 10:11 was not read.

## Likely cause, not proven

`_poll_cycle` calls `_refresh_index` inside the round that reads the sensors. `scripts/index-docs.py` may run up to 900 s there (`timeout=900`), and the `records` line
is printed only at the end of the round. Several documentation pushes were made that morning.

## To find out

The index metrics hold the duration of the last refresh; compare them with the gaps between `records` lines in the log of that day.

## Direction

Let the refresh run beside the round (own agent or a detached run with its own lock), or limit it to a short share of each round.
