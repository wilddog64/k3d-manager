# Review brief — t-rex v0.0.2 child A1b-2 live updates spec, rev 2 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude); rev 2 round: Fable and Astra now (operator 2026-12-12: "for t-rex, can you have Astra/Fable to perform review?"); both reviewed rev 1, Neon stays queued
**Reviewer:** each of Fable, Astra (`gpt-6.3-astra`) and Neon (`gemini-4-neon-medium`, when its quota resets)
separately and blind: do not read any other review of this spec. Reviewer-comparison run (operator 2026-12-12).
**Intent approved:** operator, 2026-12-12
Approval given in session ("can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"; rev 2: "approved and aslo wait for Neon review of rev 2").
Do not read `docs/assets/2026-12-12-t-rex-a1b2-astra-review.md` or any other review output; the spec's own "Review findings folded in" section is fine to read.
**Spec:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (in this k3d-manager repo)

**Intent:** An independent reviewer confirms the A1b-2 spec is safe and buildable in one worker run: live updates
cannot block a pane or grow memory, never show stale content after newer content, keep A1b-1's behaviour for clients
that do not subscribe, and every must-not rule has a mutant its named test catches.

## Task

Review the spec read-only against the t-rex code at `/Users/cliang/src/gitrepo/personal/t-rex`, branch `v0.0.2`, head
`96417514` (read with `git -C /Users/cliang/src/gitrepo/personal/t-rex show 96417514:<path>` or from the working tree,
which is clean at that head). Also read the parent plan `docs/plans/t-rex-v0.0.2-panes.md` (Children, threat model) and
the predecessor `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` §2-§4 in this repo. Report BLOCKING / SHOULD / NIT
findings, each with the spec section or file:line and a concrete failing input, interleaving or scenario, and a
verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY. Focus:

- **Concurrency:** the `SentState` sequencing lock and lock order (item 3) against A1b-1's existing locks in
  `src/server/session.rs`; the updater's `try_send` and in-queue counters; `snapshot` holding `SentState` across
  blocking sends; teardown order (item 7) — deadlocks, lost or duplicated `pane_exited`, a stuck `awaiting_resync`,
  counters that leak when frames are dropped.
- **Ordering claims:** `pane_created` before any push; final rows before `pane_exited`; no regression after a snapshot.
  Find an interleaving that breaks one, if any.
- **The two deliberate changes** (opt-in `subscribe`; `resync` instead of a pushed full screen): sound? Anything A2
  would need that the protocol now lacks?
- **Budget and sizes:** 8 frames / 4 MiB against `FRAME_QUEUE = 16` and `MAX_FRAME`; permits released exactly once; the
  early budget stop; the cost limiter on a 1000×1000 pane.
- **Rev 2 additions:** `published`, `announced_to`, `in_flight: Option<u64>` and the two A1b-1 race fixes (item 2);
  orderly-shutdown wait (item 8); the test-only delay knob (item 10). Do these hold, and do they change anything for
  unsubscribed clients beyond what the spec admits?
- **Tests and mutants:** each of tests 1-20 implementable, deterministic enough for CI on Ubuntu and macOS, red on
  `96417514` as the pre-fix note says; each mutant M-a..M-q caught by its named test and not by an earlier failure.
  Flag any timing-based assertion likely to flake.
- **Scope:** Files complete; A1b-1 tests really unchanged; fits one worker run.

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2-live-updates.md` (the spec), `docs/plans/t-rex-v0.0.2-panes.md`,
  `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md`
- t-rex (read-only, absolute path above): `src/server/session.rs`, `src/wire.rs`, `tests/pane.rs`, `tests/fixtures/`,
  `docs/ui-protocol.md`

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
