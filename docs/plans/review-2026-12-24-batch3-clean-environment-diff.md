# Review brief: workers and land tests start without session credentials (landed diff)

**Status:** READY for review, 2026-12-24
**Intent approved:** operator, 2026-12-24
**Approval words:** "approved" (AE-E1 and AE-E2 of the spec below; this is AE-E2, one real Codex task and one real Neon review)
**Role:** blind, read-only review. Change no file.
**Also:** the live check AE-E2 of [`v1.51.1-batch-3-agent-environment.md`](v1.51.1-batch-3-agent-environment.md): this review itself starts through the new program.

## Part 1: your environment, names only

Run this one command and copy its output into your answer. It prints names, never a value:

`python3 -I -c 'import os; print(" ".join(sorted(os.environ)))'`

Do not run `env`, `set`, `printenv` or `export`, and print no value of any variable.

## Part 2: the review

Read `bin/k3dm-clean-env`, and each place in `bin/k3dm-codex-dispatch` that uses it (`grep -n clean`). The plan is the spec linked above. Answer:

1. Is there a start of codex, agy, a land test or the fast gate that does not go through the program?
2. Can a variable whose name contains TOKEN, SECRET, PASS, KEY, CRED or AUTH reach a worker or a land test in any way, also with `K3DM_DISPATCH_ENV_KEEP`?
3. Does the program lose an exit code, a signal, standard input or an argument with spaces?
4. What does a worker need for normal work that the allowed list does not have?

For each finding: file and line, what goes wrong, a concrete example, and blocking or not. If there is none, say so. End with one line: `VERDICT: READY`, `READY WITH FIXES` or `NOT READY`.

## Files

- `docs/reviews/` : read-only; write nothing, give the review as your last message.
