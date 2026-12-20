# Blind review brief: t-rex v0.0.2 A1b-2b-2, rev 7 (row updates)

**Status:** review brief, 2026-12-20
**Repo / branch:** spec in `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Intent approved:** operator, 2026-12-15
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files, build nothing outside your own temp folder

## What to review

The spec under Files. Landed code, read only: `~/src/gitrepo/personal/t-rex`, branch `v0.0.2`, commit `698093f`, above all `src/server/session.rs`,
`tests/pane.rs` and `docs/ui-protocol.md`.

## Questions

1. Does rev 7 close findings 1 to 10 of `docs/reviews/2026-12-20-trex-a1b2b2-rev6-neon.md`? Name each one that is still open.
2. Is the table of landed tests complete now? Go through every landed test that uses `synced`, builds an `OutFrame`, or expects `resync` or `screen`.
3. Did the fixes bring a new fault, above all the wait on `rep.cv` that leaves `dirty` set, and `NeedResync` on an exited pane?
4. Are tests 12, 13, 15 and 19 buildable as written now, and red on their mutants?

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md` (read only)
- `docs/reviews/2026-12-20-trex-a1b2b2-rev6-neon.md` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
