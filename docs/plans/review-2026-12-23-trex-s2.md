# Review brief: t-rex child S2, scroll back in a shell pane (spec)

**Status:** review brief, 2026-12-23
**Repo / branch:** `t-rex` `v0.0.2`, read only; the spec is in `k3d-manager` `k3d-manager-v1.51.1`
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); "we probably can use Astra 6.2/6.3 to review" (operator, 2026-12-23)
**Intent approved:** operator, 2026-12-15
**Intent:** An independent reviewer looks for a way that scrolling changes the live screen, types into a shell, or breaks a client that talks to an old server, before anything is built.
**Reviewer role:** blind, read-only; do not read `memory-bank/`, `docs/reviews/` or other review briefs

## Task

Review `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/plans/t-rex-v0.0.2-child-s2-scroll-back.md` against the t-rex code at the head of `v0.0.2`. The t-rex
checkout is `/Users/cliang/src/gitrepo/personal/t-rex` (branch `v0.0.2`, `06092aa`). The pinned sources of crossterm 0.29.0 and vt100 0.18.1 are in
`~/.cargo/registry/src/`. Judge it as it stands. Every probe you start must end by itself. Change no file in either repository. Answer:

1. Are the facts true (file:line), also those about vt100?
2. Can a `history` request change what the server pushes, a snapshot, or another reader? Check the locks and each error path.
3. Is `len_seen` right in every case: a full buffer, `clear`, a resize, the alternate screen, a lost reply?
4. Is the old server found safely? What happens before the first `screen` frame arrives, and with an old client on a new server?
5. Can the wheel or a key reach the wrong pane, get lost, or type into a shell? Check the prefix, the close question, zoom, focus change and paste.
6. Can the view stay open or a request stay open for ever?
7. Which must_not has no test that can fail? Which landed test breaks and is not named? Is each mutant caught by the test that is named?
8. Can the worker build this in one round, or must it be split? If split, where?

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
