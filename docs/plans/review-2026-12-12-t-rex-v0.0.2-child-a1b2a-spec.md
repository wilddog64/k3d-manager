# Review brief — t-rex v0.0.2 child A1b-2a exit ownership spec, rev 1 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude); first half of the split A1b-2 spec
**Reviewer:** Astra (`gpt-6.3-astra`), blind: do not read any other review output or anything in `docs/assets/`; the spec's own "Review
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

- **Concurrency:** `claim_exit` holding `output` then `pane.state`; the creation counter taken before the spawn request;
  `wait_creation` in `orderly_shutdown` with its 7 s bound against the 5 s write timeout, the daemon loop and a service
  manager's stop timeout. Find an interleaving that loses, doubles or reorders an exit, leaks the counter, or deadlocks.
- **Publish on a failed `pane_created` send**, and the guard's `Drop` publishing on early error paths.
- **Writer thread:** it removes a pane from the map after writing its exit; check that against stale claims.
- **Tests U1-U9, I1, I2:** deterministic on Ubuntu and macOS CI; each mutant M-a..M-j caught by its named test.
- **Scope:** Files and Contract readers complete at `96417514`; the 31 existing `tests/pane.rs` tests really unchanged.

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
