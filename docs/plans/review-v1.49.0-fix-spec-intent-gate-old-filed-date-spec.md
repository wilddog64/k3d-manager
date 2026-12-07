# Blind review brief — v1.49.0 P2 fix (spec intent gate skipped for an old Filed date)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" / "we should complete Plan 2 instead pushing it to next release so let's get that start" / "get start small idea lane L235, L232 started" (covers writing and blind-reviewing these specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-spec-intent-gate-old-filed-date.md` (the spec under review); scripts/lib/spec_intent.py (whole), bin/k3dm-codex-dispatch (the start call ~:1160 and how a review brief is gated), Makefile check-spec-intent, scripts/tests/bin/test_spec_intent.py, docs/bugs/2026-12-05-spec-intent-gate-skipped-for-old-filed-date.md; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. After removing the Filed/first-commit exemption, which callers break: resume of an old dispatch, review briefs, old specs re-dispatched? Is that intended per the bug doc, and is it tested?
2. Are the rewritten existing tests still meaningful (not weakened), and does the subprocess test still prove no yaml import on the refusal path?
3. Any way left for start or the CLI to supply a date (N4)?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files lists every file the change touches, including existing tests that need edits; contract readers were found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
