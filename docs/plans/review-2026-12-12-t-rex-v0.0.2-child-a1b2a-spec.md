# Review brief — t-rex v0.0.2 child A1b-2a exit ownership spec, rev 3 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude); rev 3 round; Astra reviewed rev 1 and rev 2, NOT READY each time
**Reviewer:** Fable, blind: do not read any other review output or anything in `docs/assets/`; the spec's own "Review
findings folded in" table is fine to read.
**Intent approval words:** "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Intent approved:** operator, 2026-12-12
**Spec:** [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md) (in this k3d-manager repo)

**Intent:** An independent reviewer confirms the exit-ownership fix is safe and buildable in one worker run: no pane exit is lost,
doubled, or sent before the pane was announced, the server cannot hang or deadlock because of the new wait, and every
must-not rule has a mutant its named test catches.

## Task

Review the spec read-only against the t-rex code at `/Users/cliang/src/gitrepo/personal/t-rex`, branch `v0.0.2`, head
`96417514` (working tree clean at that head). You may build and test in a scratch copy under `$TMPDIR` (cargo offline). Report BLOCKING / SHOULD / NIT findings, each with the spec section
or file:line and a concrete failing input, interleaving or scenario, and a verdict: READY TO DISPATCH / READY WITH
FIXES / NOT READY. Focus:

- **Concurrency:** the counted `Claim` under the `output` lock; `admit_bye` folding the report loop, `closing` and the
  full-channel retry; `gate` with `begin_stop` and `try_begin_exit`; `delivered` set by the writer; `begin_attachment`
  refusing after 1 s. Find an interleaving that loses, doubles or reorders an exit, leaks a counter, deadlocks, or
  leaves the server unable to accept a client again.
- **Refusal path:** `handle` returning before `ready()`; the slot, the closer and `prev_writer` afterwards.
- **Shutdown:** the shared 7 s deadline, what is dropped when it passes, SIGTERM at any point.
- **Known test gaps the author names:** no test drives `handle`'s refusal path itself, and the `begin_stop` call in
  `daemon.rs` has no test. Say whether each needs one before dispatch, and the smallest deterministic test if so.
- **Tests U1-U25, I1, I2:** deterministic on Ubuntu and macOS CI; each mutant M-a..M-z caught by its named test.
- **Scope:** Files and Contract readers complete at `96417514`; the 31 existing `tests/pane.rs` tests really unchanged; one
  worker run.

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2a-exit-ownership.md` (the spec), `docs/plans/t-rex-v0.0.2-panes.md`, `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md`
- t-rex (read-only, absolute path above): `src/server/session.rs`, `src/server/daemon.rs`, `src/server/listen.rs`,
  `src/wire.rs`, `tests/pane.rs`, `tests/fixtures/`, `docs/ui-protocol.md`

## What NOT to Do

- Read-only: do not edit any file in either repo, commit, push, open a PR, or run anything networked. You may build
  and run t-rex's existing tests read-only in a scratch copy under `$TMPDIR` if useful.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input or interleaving.
must_not:
  - id: N1
    text: The review edits a file in either repo or runs a networked command.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads the review, checks each finding against the code, and both repos show no changes."
```
