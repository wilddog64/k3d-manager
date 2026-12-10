# Blind review brief — v1.49.0 P2 fix (webhook make-job lock leaks when job setup raises)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" / "we should complete Plan 2 instead pushing it to next release so let's get that start" / "get start small idea lane L235, L232 started" (covers writing and blind-reviewing these specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-webhook-make-job-lock-leak.md` (the spec under review); bin/k3dm-webhook (HTTP /api/v1/make route ~:3190-3265, Slack thread k3dm route ~:990-1020, _start_bot_thread), scripts/lib/webhook/lifecycle.py (_run_make_target ~:160-250), the webhook make-job tests under scripts/tests/bin/, docs/bugs/2026-12-06-webhook-make-job-lock-leaks-when-job-setup-raises.md; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Is release-on-BaseException at each site correct with the _JOB_OVERLAP_LOCK nesting — can the lock ever be released twice (guard plus the thread's finally) if Thread.start raises after the thread began, or never?
2. Is lifecycle.py's pre-try code (escape_label) a reachable leak that should be in scope?
3. Do the 8 tests prove N1-N3 without timing races; is the live check (two sequential fix-list makes) safe and sufficient?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files lists every file the change touches, including existing tests that need edits; contract readers were found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
