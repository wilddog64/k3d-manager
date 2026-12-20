# Review brief — fast gate test selection for docs-only changes (read-only)

**Status:** READY — 2026-12-14 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: do not read any other review output, `memory-bank/`, or anything under `docs/assets/` named `*-review.md`.
**Approval:** operator 2026-12-14: "that need to be fixed first. file a bug and have Fable/Neon reviewed then send me intent"
**Intent approval words:** "have Fable/Neon reviewed" (review run only; the spec's own intents are asked separately)
**Intent approved:** operator, 2026-12-14
**Intent:** An independent reviewer confirms the fix that stops docs-only pushes from running unrelated test suites can be built as written and does not drop a test that really checks a changed doc.

## What to review

1. Can one worker build it from the spec alone? Name anything that must be guessed (pattern loop, table format, how a
   table line is parsed, where `add_test` is called, what happens to a top-level `*.md` with no table entry).
2. Coverage loss: find every test under `scripts/tests` (not `host/`) that reads a real `*.md` file of the repository
   (not a fixture it writes itself) and say whether the changed selection still picks it when that file changes. The
   spec claims only `machine_setup_acceptance.bats` (README.md) and `test_check_agent_docs.py` (CLAUDE/AGENTS/GEMINI)
   read top-level docs; check it.
3. Are tests that name a doc only by its bare name (for example `progress.md` in a fixture) correctly dropped?
4. Do `FG-N1` and `FG-N2` go red on today's `scripts/ci/fast_gate.sh` through the named tests? Is the positive control
   (FG-3) real?
5. Callers and readers of `fast_gate.sh` selection and output: grep them all; is the Contract readers section complete
   (including `bin/k3dm-codex-dispatch` land and `make fast-gate`)? Is the claim that CI does not call the fast gate true?
6. bash 3.2 compatibility of the change (macOS `/bin/bash`).
7. Are the intents honest about what each piece of evidence shows?

## Files

- `docs/bugs/2026-12-14-fast-gate-runs-unrelated-heavy-suites-on-docs-only-pushes.md`
- `scripts/ci/fast_gate.sh`
- `scripts/etc/fast-gate/static.list`
- `scripts/tests/lib/fast_gate.bats`
- `.githooks/pre-push`
- `bin/k3dm-codex-dispatch`
- `Makefile`

## Rules

Read-only: no file edits, commits, network calls, Keychain, live clusters or hosts. Do not print real secrets.

## Output

A verdict: READY / READY WITH FIXES / NOT READY. Findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix. Say what you checked and found fine.
