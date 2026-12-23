# Review brief: t-rex children S2a and S2b, scroll back in a shell pane (specs, check of the changes)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex` `v0.0.2`, read only; the spec is in `k3d-manager` `k3d-manager-v1.51.1`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way that scrolling changes the live screen, types into a shell, or breaks a client that talks to an old server, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-s2a-scroll-server.md` and then `t-rex-v0.0.2-child-s2-scroll-back.md` in the same folder (it builds on the first) against the t-rex code at the head of `v0.0.2`. The t-rex
checkout is `/Users/cliang/src/gitrepo/personal/t-rex` (branch `v0.0.2`, `06092aa`). The pinned sources of crossterm 0.29.0 and vt100 0.18.1 are in
`~/.cargo/registry/src/`. Judge them as they stand. Every probe you start must end by itself. Change no file in either repository.
Two reviews came before. The "Known limits" of both specs are proposed to the owner, who decides on them after this review: do not report them again, but say so if one is described wrongly. Answer:

1. Does the text contradict itself or the code anywhere (locks, ranges, answers, order of rules, closing of a view)?
2. Can the worker build S2a alone in one round, and does it land without harm? Then S2b?
3. Is each mutant caught by the test that is named?
4. Is there a case, apart from the known limits, where the wheel, a key or a paste is lost, goes to the wrong pane, or leaves the terminal with a captured mouse?

Report only findings that make the spec wrong, unsafe or not buildable, each with section, file:line and a way to show it.
End with a verdict: READY, READY WITH FIXES or NOT READY. Write the review as your final message.

## Files

Read only; the review writes nothing.

- `src/client/attach.rs`
- `src/client/keys.rs`
- `src/client/screen.rs`
- `src/client/session.rs`
- `src/client/widget.rs`
- `src/server/session.rs`
- `src/settings.rs`
- `src/wire.rs`
- `tests/attach.rs`
