# Review brief: t-rex child S2b, client side of scroll back (code and tests)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex`, branch `task/v0.0.1/trex-s2b-scroll-client`, read only; base `924a5fc`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer checks code and tests that one person wrote both of, and looks for a way that the wheel or a key types something wrong into a shell, hides the live screen, stays stuck on old lines, or takes the mouse when it must not.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

The code is in `/Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/trex-s2b-scroll-client`; see `git diff 924a5fc HEAD` there. The spec is
`/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-s2-scroll-back.md`; the server's messages are in `docs/ui-protocol.md`, section "Older lines". All four batches of the spec are in this one commit. The same author wrote most of the code and the tests, so trust neither. Change no file. Every probe you start must end by itself. Answer:

1. Does the code do each of the 10 parts of the spec's Change section? Name each part that is missing or different.
2. Is there an order of keys, pastes, wheel turns, server frames, focus changes, sizes or pane ends that sends wrong bytes to a pane, loses a key, leaves a view open that must close, or shows old lines as if they were live?
3. Which fault in the new code would all the new tests let through? Give the changed line.
4. Do the tests depend on time or load so that they can fail on a slow machine? Can the test helper `attach_through` stop the test process itself or leave a process behind?

Known and intended: a window resize between a close key and a later key keeps the landed rule (`resize_after_close_key_without_a_paste_is_as_before`); only a mouse event uses the new rule of part 4.
Do not report the "Known limits" of the spec. Report only findings with file:line and a way to show them. End with READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/session.rs`
- `src/client/attach.rs`
- `src/client/keys.rs`
- `src/client/widget.rs`
- `src/settings.rs`
- `src/wire.rs`
- `tests/attach.rs`
- `README.md`
- `docs/ui-protocol.md`
