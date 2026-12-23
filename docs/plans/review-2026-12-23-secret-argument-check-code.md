# Review brief: the secret argument check (code and tests)

**Status:** review brief, 2026-12-23
**Repo / branch:** `k3d-manager`, branch `task/v1.51.1/v1511-b2c2-secret-argv`, read only; base `92ed7f50`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks code and tests that one person wrote both of, and looks for a way that a secret in a program argument gets through, that the message shows a secret, or that a normal commit is refused for no reason.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The code is in `/Users/cliang/.local/share/k3d-manager/worktrees/v1.51.1/v1511-b2c2-secret-argv`; see `git diff 92ed7f50 HEAD` there. The spec is
`/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/v1.51.1-batch-2c2-secret-argument-check.md`. The same author wrote most of the code and the tests, so trust neither. Change no file; make probe repositories only in a new temporary folder. Answer:

1. Does the code do each of the 5 parts of the spec's Change section? Name each part that is missing or different.
2. Which usual way to write one of the 14 forms gets through? Give the line. Leave out the "Known limits" of the spec.
3. Which safe and usual line is refused? Give the line.
4. Is there a state of the index, the working tree or the environment (a partial commit, a merge, a rename, a deleted file, a link, a file name with special characters, `GIT_*` variables, a different current folder) in which the hook passes a new place, refuses a good commit, or shows the text of a line?
5. Which fault in the new code would all the new tests let through? Give the changed line.
6. Can a long line make a rule very slow?

Report only findings with file:line and a way to show them. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `scripts/lib/secret_argv.py`
- `scripts/check-secret-argv.py`
- `scripts/etc/agent/secret-argv-allowlist`
- `.githooks/pre-commit`
- `Makefile`
- `scripts/tests/bin/test_secret_argv.py`
- `docs/howto/secret-arguments-check.md`
