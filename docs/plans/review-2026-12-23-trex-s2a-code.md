# Review brief: t-rex child S2a, server side of scroll back (code and tests)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex`, branch `task/v0.0.1/trex-s2a-scroll-server`, read only; base `06092aa`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks code and tests that one person wrote both of, and looks for a way that a scroll request changes the live pane, types into a shell, blocks the server or gives a wrong answer.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The code is in `/Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/trex-s2a-scroll-server`; see `git diff 06092aa HEAD` there. The spec is
`/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-s2a-scroll-server.md`. The same author finished the code and wrote the tests, so trust neither. Change no file. Every probe you start must end by itself. Answer:

1. Does the code do each part of the spec's Change section? Name each part that is missing or different.
2. Is there an order of requests, output, resize, exit or disconnect that gives a deadlock, a wrong reply, two replies, no reply, or a change in the live pane?
3. Which fault in the new code would all 11 tests let through? Give the changed line.
4. Do the tests depend on time or load so that they can fail on a slow machine?

Do not report the "Known limits" of the spec. Report only findings with file:line and a way to show them. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/server/session.rs`
- `src/wire.rs`
- `docs/ui-protocol.md`
