# Review brief — t-rex v0.0.2 child A1b-2b live updates spec, rev 3 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude); retargeted from the split A1b-2 rev 2 (Fable and Astra reviewed that one) to its second half
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: do not read any other review output or anything in `docs/assets/`; the spec's own "Review
findings folded in" table is fine to read.
**Intent approval words:** "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Intent approved:** operator, 2026-12-12
**Spec:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (in this k3d-manager repo)

**Intent:** An independent reviewer confirms the live-updates spec is safe and buildable: live updates cannot block a pane or grow
memory, never show stale content after newer content, keep the existing behaviour for clients that do not subscribe, and
every must-not rule has a mutant its named test catches.

## Task

Review the spec read-only against the t-rex code at `/Users/cliang/src/gitrepo/personal/t-rex`, branch `v0.0.2`, head
`96417514` (working tree clean at that head). It builds on the sibling spec A1b-2a, whose contract is inlined in the spec; treat that contract as landed. Report BLOCKING / SHOULD / NIT findings, each with the spec section
or file:line and a concrete failing input, interleaving or scenario, and a verdict: READY TO DISPATCH / READY WITH
FIXES / NOT READY. Focus:

- **Concurrency:** `SentState` as the sequencing lock, `ClaimBy`, the exit step, the shutdown wait and teardown order:
  deadlocks, a lost or doubled `pane_exited`, a pane stuck in `NeedResync` or `ResyncSent`, permits that leak.
- **Ordering:** `pane_created` before any push; final rows before `pane_exited` except where the spec says otherwise.
- **Defer-on-full:** skipping an update without a resync really leaves the client's baseline valid; rotation is fair.
- **Sizes:** 8 entries and 4 MiB against `FRAME_QUEUE = 16` and `MAX_FRAME`; a 1000x1000 pane; the duty cycle.
- **Tests and mutants:** deterministic on Ubuntu and macOS CI; each mutant caught by its named test.
- **Final screen on exit:** a pane with no baseline gets its final screen pushed as one entry before `pane_exited`.
- **Scope:** is the proposed cut into 2b-1 and 2b-2 right, and does each part land green on its own? Files and Contract readers complete?

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b-live-updates.md` (the spec), `docs/plans/t-rex-v0.0.2-panes.md`, `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md`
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
