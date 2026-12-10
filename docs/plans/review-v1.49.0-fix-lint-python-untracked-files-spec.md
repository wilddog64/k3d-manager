# Blind review brief — v1.49.0 P2 fix (lint-python skips untracked worker files)

**Status:** REVIEW BRIEF round 1 — 2026-12-07 (spec rev 1) · reviewer: Neon (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-07
**Intent approval words:** "please write specs for 4 P2 bug fixes" / "we should complete Plan 2 instead pushing it to next release so let's get that start" / "get start small idea lane L235, L232 started" (covers writing and blind-reviewing these specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-fix-lint-python-untracked-files.md` (the spec under review); Makefile lint-python target (~:1636-1660), .github/workflows/ci.yml lint step, scripts/tests/bin/test_test_shard.py, docs/howto/makefile.md, docs/howto/agent-audit.md, docs/bugs/2026-12-05-lint-python-skips-untracked-worker-files.md; `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Is `git ls-files --cached --others --exclude-standard` correct for both calls (pathspec, deleted-but-tracked files, untracked nested repo dirs, files with spaces)? Should a `[ -f ]` guard be added, and what breaks without it?
2. Does the test harness (Makefile copy in a scratch repo, stub RUFF) really exercise the real recipe, and does it assert it is not the real repo?
3. Are all mutants meaningful (not equivalent)?

Also check generally: every file:line citation is accurate at HEAD; every must_not is red on pre-change code or tied to a named non-equivalent mutant; every new test is named; ## Files lists every file the change touches, including existing tests that need edits; contract readers were found by grep.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
