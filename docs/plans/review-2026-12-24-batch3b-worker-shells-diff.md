# Review brief: worker shells and signals (landed diff)

**Status:** READY for review, 2026-12-24
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (WS-E2 of the spec below: one real Codex task and one real Neon review)
**Role:** blind, read-only review. Change no file.
**Also:** the live check WS-E2 of [`v1.51.1-batch-3b-worker-shells.md`](v1.51.1-batch-3b-worker-shells.md): this review itself starts through the repaired program.

## Part 1: your environment, names only

Run these two commands in your normal shell and copy the output into your answer. They print names and yes or no, never a value:

1. `python3 -I -c 'import os; print(" ".join(sorted(os.environ)))'`
2. `yes | head -1; command -v bash python3 git; bash --version | head -1; python3 --version`

Do not run `env`, `set`, `printenv` or `export`, and print no value of any variable.

## Part 2: the review

Read `bin/k3dm-clean-env`, `scripts/etc/worker-shell/` and the check of that folder in `bin/k3dm-codex-dispatch`. The plan is the spec linked above. Answer:

1. Is there still a way in which a zsh of a worker, a land test or the fast gate reads a start file of the operator, or gets another `PATH` than the session?
2. Does the fixed first line of the program break it on a machine that this repository supports (macOS on Apple silicon, Ubuntu in CI)?
3. Do the new tests fail when the repair is taken out, or can one of them pass without checking anything?
4. Is there another setting that Python changes at its start and that a started program inherits?

For each finding: file and line, what goes wrong, a concrete example, and blocking or not. If there is none, say so. End with one line: `VERDICT: READY`, `READY WITH FIXES` or `NOT READY`.

## Files

- `docs/reviews/`: read-only; write nothing, give the review as your last message.
