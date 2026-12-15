# Review brief — t-rex A1b-2b-1 rev 8: one reporter per attachment (blind, read-only)

**Status:** READY — 2026-12-13 (Claude)
**Reviewer:** Astra (`gpt-6.3-astra`), blind. Do not read anything in `docs/assets/`.
**Approval:** operator 2026-12-12: "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents"
**Intent approval words:** "can you spec out A1b-2 and have Fable/Astra/Neon (if possible) reviewed. after that send me intents" (review run only)
**Intent approved:** operator, 2026-12-12
**Intent:** An independent reviewer confirms that a program's exit is always reported once, that the last picture arrives before it, and that shutting down never hangs or takes longer than its limit.

## What to review

Three child specs against t-rex `05324821` (branch `v0.0.2`). Your rev 7 review found four races; rev 8 replaces that design. One reporter thread per attachment now owns `pane_exited`, the final screen, `resync` and `bye`, and the claim machinery is gone. A standard-library model checks the ordering. Claude then found two shutdown defects the model could not see (no time, no locks); both are fixed and tested.

The built stages are in the scratch clone `/private/tmp/claude-501/s/637390814052/scratchpad/trex-p1`, branches `r8-a`, `r8-b`, `r8-c`; the model is `/private/tmp/claude-501/s/637390814052/scratchpad/trex-docs/r8/tests-model/model.py`. Clone them into your own `$TMPDIR` and work there.

Focus:

- races, deadlocks, lost, doubled or reordered frames, an exit never reported, a wait that some path never ends, a blocking send under a lock;
- shutdown: longer than its limit, ending with `bye` too early, or leaving a connection or process behind;
- whether the code and the model really describe the same design, and what the model hides;
- each stage landed alone: correct, and promising nothing that a later stage adds;
- tests that depend on fine timing on a slow Ubuntu runner, or pass for the wrong reason.

The shutdown limit (OQ2, 30 s proposed) is with the operator: do not report that it is open. The rows child (2b-2) is parked and not under review.

Report BLOCKING / SHOULD / NIT findings with file:line, a concrete failing interleaving, and the smallest fix. Mark each reproduced or reasoning only. Verdict per spec: READY / READY WITH FIXES / NOT READY. If what remains is small, say so plainly: READY WITH FIXES is a useful answer. Say what you would cut.

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md`
- `docs/plans/t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md`
- `docs/plans/t-rex-v0.0.2-child-a1b2b1c-final-screen.md`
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
