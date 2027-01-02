# Bug: the embedding counter stops for five minutes after one busy database

**Status:** OPEN
**Priority:** P3 (proposed; counts are too low when two programs write at once, and the test is red by chance on a slow computer)
**Introduced by:** `2b7e12bc`
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
**Waiting on:** spec — since 2027-01-01
**Prior art:** `docs/bugs/2026-12-29-embed-usage-test-fails-the-day-after-its-fixed-date.md` — read, same test, other cause; exact-slug search of `docs/bugs/` and `docs/issues/`; similarity search not run

## Symptom

CI run 52986324865 on `c27c82e6`, job `test-python`: `test_record_today_and_atomic_multi_process_additions`, `assert 207 == 400`, with "embedding usage counter unavailable: OperationalError". The other 6529 tests passed. The commit does not touch this code.

## Cause, from the code

`scripts/lib/hermes/embed_usage.py`: `record` waits at most 0.5 s for a locked database. After any error `_fault` switches the counter off for 300 s in this process, and all counts of that time are lost. Two processes that write at once on a slow disk reach this. The text of the error was not in the log, so "locked" is concluded, not seen.

## Direction, not decided

A busy database is not a broken one: wait longer or try again, and keep the pause of five minutes for real faults. The counter must still never hold up the caller for long.
