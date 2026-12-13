# Review brief — t-rex v0.0.2 children A1b-2b-1a and A1b-2b-1b, rev 7 (blind, read-only)

**Status:** READY — 2026-12-12 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind. Do not read anything in `docs/assets/`; the findings tables in the specs are fine to read.
**Intent approval words:** "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that live updates and shutdown (part 1a) and the final screen (part 1b) are each safe to build and land on their own, and that a closing program is always reported or the connection visibly ends without a goodbye.

## Task

Review both specs against t-rex at `/Users/cliang/src/gitrepo/personal/t-rex`, branch `v0.0.2`, head `05324821`. Both were built and run. The prototype is a kept clone at `/private/tmp/claude-501/s/637390814052/scratchpad/trex-p1/`, commit `a4c66b1` for 1a and `ed973b3` for 1b on top of it. Copy it to `$TMPDIR` before running anything, and check that the spec's blocks are the code in those commits.

Check that each rev 5 finding marked applied is really closed. The shutdown limit (OQ2, 30 s proposed) is with the operator: do not report that it is open; do report text that contradicts it or another way to lose an exit. The rows child (2b-2) is parked and not under review. Focus:

- deadlocks, lost, doubled or reordered frames, an exit never reported, leaked permits, shutdown that never ends or ends with `bye` too early;
- 1a landed alone: correct, and promising nothing about a final screen;
- tests that depend on fine timing on a slow Ubuntu runner, and tests that pass for the wrong reason;
- size: 1a is about 530 net production lines. Name anything that can go without losing a guarantee.

One earlier unit run of rev 6 hung for over three minutes and was never explained; 90 later runs were clean. If you can see a cause in the code, say so.

Report BLOCKING / SHOULD / NIT findings with file:line, a concrete failing input or interleaving, and the smallest fix. Verdict per spec: READY / READY WITH FIXES / NOT READY. Mark each finding reproduced or reasoning only.

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b1a-subscribe-shutdown.md`
- `docs/plans/t-rex-v0.0.2-child-a1b2b1b-final-screen.md`
- `docs/plans/t-rex-v0.0.2-panes.md`

## What NOT to Do

- Do not edit any file in either repo or in the kept clone, commit, push, open a PR, or run anything networked. Never print an environment.
- The Mac runs warm: one cargo command at a time, offline, `-j 2`, started with `nice -n 15`.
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
