# Blind review brief — t-rex v0.0.2 A1b-2b-1, rev 10 (three children)

**Status:** review brief, 2026-12-19
**Repo / branch:** specs in `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the specs' own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files, build nothing outside your own temp folder

## What to review

The three specs under Files, above all each "Changes since rev 8" section. Reference code, read only: `~/src/gitrepo/personal/scratch/trex-r8/trex`, branches `r8-a` (`d61596f`, rev 8 with red probes) and
`r9-fix` (`be78cb8`, candidate fixes); landed code: `0532482`.

## Questions

0. This is a re-check: does rev 10 close findings 1 to 13 of `docs/reviews/2026-12-19-trex-a1b2b1-rev9-neon.md`? The reference code was not changed; the spec says where it must not be copied.
1. Does each rev 9 change close Astra's finding (B1 to B5, S1 to S3, S5) in the spec, and does the reference code do what the spec says? Name any ordering that still breaks `bye`, the last output or the deadline.
2. Is the new leaf lock `admit` free of deadlock with the lock-order table? Can anything still send to the client without `offer` after the deadline (command threads included)?
3. `kill_remaining`: can it signal a process group that is already gone and reused? Is setting the status under `pane.state` together with the reap enough?
4. Does each child land alone and leave the server correct? Is any rev 8 text still in conflict with the changes?
5. Is each new test red on its mutant, and free of sleeps that decide the result?

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md` (read only)
- `docs/plans/t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md` (read only)
- `docs/plans/t-rex-v0.0.2-child-a1b2b1c-final-screen.md` (read only)
- `docs/reviews/2026-12-18-trex-a1b2b1-rev8-astra.md` (read only)
- `docs/reviews/2026-12-19-trex-a1b2b1-rev9-neon.md` (read only)

## Output

A verdict per child (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
