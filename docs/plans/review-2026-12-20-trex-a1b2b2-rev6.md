# Blind review brief: t-rex v0.0.2 A1b-2b-2, rev 6 (row updates)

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

1. Are the facts right against the landed code? Is any reader or writer of `PaneSent`, `OutFrame`, `snapshot_stream` or `report_pass` missing?
2. Change 5 ends a pass at the first refusal. Can a pane's update, its exit or `bye` then wait for good, or can a wake be lost (byte limit, permit drop, the pause in change 6)?
3. Can a client's picture differ from the real screen: captured mark against cells, resize during a pass, a blank baseline, wide characters, a refused update, rows split over frames?
4. Is the table of landed tests that change complete? Find every landed test that turns red under the new rules.
5. Is each new test red on the mutant it is paired with, and free of sleeps that decide the result? Are 11, 12, 13 and 19 buildable as described?
6. Does the pause hurt an exit, `bye` or the shutdown limit of 30 s?

## Files

- `docs/plans/t-rex-v0.0.2-child-a1b2b2-rows.md` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
