# Review brief — t-rex v0.0.2 children A1b-2b-1 and A1b-2b-2, rev 5 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind: do not read any other review output or anything in `docs/assets/`. The findings tables near the end of each spec are fine to read; judge the current text yourself.
**Intent approval words:** "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Intent approved:** operator, 2026-12-12
**Specs, in landing order:** `t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md` (2b-1), then `t-rex-v0.0.2-child-a1b2b2-rows.md` (2b-2)

**Intent:** An independent reviewer confirms that the two halves of the live-updates work are each safe to build and land on their own, that live updates cannot block a pane, grow memory or show old content after new, and that every must-not rule has a deliberate breakage its named test catches.

## Task

Review both specs read-only against the t-rex code at `/Users/cliang/src/gitrepo/personal/t-rex`, branch `v0.0.2`, head `05324821` (A1b-2a is landed there). Part 1 (2b-1) was built and run on a scratch clone that no longer exists, and its code blocks are the code that ran; part 2 (2b-2) has not been built. Rev 4's findings are in the tables: check that each one marked applied is really closed. The shutdown question OQ2 is with the operator and is open on purpose: do not report it as a finding, but do report any text that contradicts it or any further way to lose a last screen or an exit. A worker builds each spec without seeing the other documents, so a wrong or contradictory spec becomes wrong code. Focus:

- **Concurrency:** the sequencing lock, `ClaimBy`, the exit step, the shutdown wait, teardown order: deadlocks, lost, doubled or reordered frames, a pane whose exit is never reported, leaked permits, starvation.
- **The cut:** does 2b-1 compile, pass its own tests and stand alone without 2b-2; does 2b-2's inlined contract match what 2b-1 leaves behind; which 2b-1 tests or mutants break when 2b-2 lands, and does 2b-2 list them all.
- **Tests and mutants:** each passes on a correct implementation on Ubuntu and macOS; each mutant goes red on its named test for the stated reason; name any that is vacuous, flaky or contradicts the design.
- **Inlined A1b-2a contract:** does it match the landed code.
- **Acceptance and intents:** do they claim more or less than the design does. Files and Contract readers complete.

Report BLOCKING / SHOULD / NIT findings, each with the spec section or file:line, a concrete failing input or interleaving, and the smallest fix. Verdict per spec: READY / READY WITH FIXES / NOT READY. Say which findings you confirmed in code or by running something, and which are reasoning only.

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`
- `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md`
- `docs/plans/t-rex-v0.0.2-panes.md`

t-rex, read-only, at the absolute path above: `src/server/session.rs`, `src/server/daemon.rs`, `src/server/listen.rs`, `src/wire.rs`, `tests/pane.rs`, `tests/fixtures/`, `docs/ui-protocol.md`.

## What NOT to Do

- Do not edit any file in either repo, commit, push, open a PR, or run anything networked.
- The Mac runs warm: at most one cargo build or test at a time, offline, started with `nice -n 15`, in a scratch copy under `$TMPDIR`. Reasoning from the code is enough for most findings.
- Report findings only; do not rewrite the specs.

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
