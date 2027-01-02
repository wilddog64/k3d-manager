# Bug: the embedding counter stops for five minutes after one busy database

**Status:** VERIFIED — 2027-01-02 (`d5814c55`, `0310c2ef`); EC-E1 passed; no live check in the plan
**Fix commit:** `d5814c55`, `0310c2ef`
**Priority:** P3 (proposed; counts are too low when two programs write at once, and the test is red by chance on a slow computer)
**Introduced by:** `2b7e12bc`
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
**Intent approval words:** "yes" to "Do you approve the check EC-E1, so that Luna can build the repair of the embedding counter?"; the question showed the code of the check
**Intent approved:** operator, 2027-01-02
**Approval:** operator, 2027-01-02, "yes" to "Do you approve that the landing of the embedding counter repair also changes the test file `scripts/tests/bin/test_prior_art.py`, which was not in the plan?"
**Branch:** `k3d-manager-v1.52.2`
**Prior art:** `docs/bugs/2026-12-29-embed-usage-test-fails-the-day-after-its-fixed-date.md` — read, same test, other cause; exact-slug search of `docs/bugs/` and `docs/issues/`; similarity search not run

## Symptom

CI run 52986324865 on `c27c82e6`, job `test-python`: `test_record_today_and_atomic_multi_process_additions`, `assert 207 == 400`, with "embedding usage counter unavailable: OperationalError". The other 6529 tests passed. The commit does not touch this code.

## Cause, from the code

`scripts/lib/hermes/embed_usage.py`: `record` waits at most 0.5 s for a locked database. After any error `_fault` switches the counter off for 300 s in this process, and all counts of that time are lost. Two processes that write at once on a slow disk reach this. The text of the error was not in the log, so "locked" is concluded, not seen.

Proven for the error itself (M4, 2027-01-02, sqlite 3.54.0): a second writer gets `OperationalError`, `SQLITE_BUSY`, "database is locked". `_fault` treats it like a broken file.

## Change

`scripts/lib/hermes/embed_usage.py` only:

1. `_busy(exc)`: an `sqlite3.OperationalError` whose text contains "locked". The text, as the code already does for "no such table": an old Python has no error code there.
2. A count that meets a busy database is kept in the process, by path, day and kind. The counter is not switched off, and nothing is printed.
3. The next `record` writes the kept counts of this path together with its own, in one transaction. Only after the commit are they forgotten.
4. At the end of the process the kept counts are written once more, waiting at most 2 seconds; still busy: they are lost, with the one line of today on the error output.
5. `today()` on a busy database gives `None` for this call, and does not switch the counter off.
6. Any other error stays as today: one line, then 300 seconds of pause. One `record` still waits at most 0.5 seconds. A lock guards the kept counts, because the webhook has threads.
7. `reset()` also forgets the kept counts.

## Tests (`scripts/tests/bin/test_embed_usage.py`)

| Test | Planted mistake that turns it red |
|---|---|
| T1 another connection holds the database: three `record` calls return, each in under 2 seconds, nothing is printed; the other lets go; one more `record`: today shows 4 | busy counts as a fault; kept counts are not written |
| T2 after T1 a further `record` gives 5, not 8 | kept counts are not forgotten |
| T3 a count kept before midnight is written to its own day | the day of the later call is used |
| T4 a process that ends while the database is busy for one more second: its count is there | no write at the end |
| T5 a process that ends while the database stays busy: it ends within 5 seconds, code 0, with one line | no limit at the end |
| T6 `today()` on a busy database gives `None`, and the next `record` counts | `today()` switches the counter off |
| T7 a file that is no database: one line and the pause, as today (existing test) | every error counts as busy |
| T8 two processes with 200 counts each: 400 (existing test, the one that was red by chance) | as T1 |

Files and paths are in the test's own folder; the other connection uses `BEGIN IMMEDIATE`.

## Contract readers

Callers, no change: `scripts/index-docs.py:220`, `scripts/lib/hermes/prior_art.py:670-697` (write), `bin/k3dm-hermes:870` (reads; `None` is already handled as "no number"). The file `~/.cache/k3dm/embedding-usage.sqlite` keeps its form.

## Acceptance

```yaml
must:
  - a count that meets a busy database is written later, to the day on which it happened
  - a busy database does not switch the counter off
must_not:
  - one call holds up its caller for more than two seconds, or the end of a process for more than five
  - a count is written twice
  - a broken file is treated as busy
evidence:
  - id: EC-E1
    kind: offline
    proves: all must and must_not, by T1 to T8; T1, T4 and T6 red on the code before, the others with the planted mistake of their row
    intent: When two programs count at the same time, no count is lost, and nobody has to wait for the counter.
interface:
  - none
```

No live check: the counter is a help for the daily quota, and the test uses two real processes.

## Files

| File | Change |
|---|---|
| `scripts/lib/hermes/embed_usage.py` | the change |
| `scripts/tests/bin/test_embed_usage.py` | T1 to T6 |
| `scripts/tests/bin/test_prior_art.py` | added 2027-01-02 (see Approval): a busy counter prints nothing and its counts are written later |

## Rules for the worker

- Read the files of the table first. LF line endings, no new comments in the code beyond one line where a reader would ask why, no other change.
- Ruff on both files. Run the test file 10 times in a row; report each result.
- Commit message: `fix(hermes): a busy database no longer stops the embedding counter`. Report the commit.

## What not to do

- Do NOT touch a live cluster, `memory-bank/` or a file outside the table.
- Do NOT create a pull request, and do NOT skip hooks (`--no-verify`).

## Result of EC-E1, 2027-01-02

T1 to T8 pass; ten runs in a row were green, and five more after the last change. On the code before, T1, T4 and T6 are red. All planted mistakes of the table are caught.

Two changes by Claude after the worker:

- The write is outside the lock, so threads wait side by side and not one after the other (the webhook answers several questions at once).
- A fault of this plan: it limited the wait of one call, not of many. With a busy database each count of a long run would have waited 0.5 seconds. `test_prior_art.py` found it. Now only the first call waits; while counts are kept, the next calls try without waiting.

Not shown by a test: the lock around the kept counts. Without it two threads would have to meet within microseconds; checked by reading only.
