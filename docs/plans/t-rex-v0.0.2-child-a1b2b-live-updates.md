# t-rex v0.0.2 child A1b-2b — live screen updates (SPLIT)

**Status:** SPLIT — 2026-12-12. Rev 3.3 of this spec was reviewed by Neon (READY WITH FIXES, 4 blocking / 4 should / 4 nit) and, by Claude's decision (not yet put to the operator), cut into two child specs, each with its own design, Files, tests, mutants, Acceptance and plain-language intents, each inlining its contract. This file is history; the work is in the two children. The rev 3.3 text is in git history of this file.
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (SPLIT; history). Sibling that lands first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md)

| Child | Spec | What it adds | Tests | Mutants |
|---|---|---|---|---|
| 2b-1 | [`t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1-subscribe-resync.md) | `subscribe`, `resync`, the updater thread and its duty cycle, `Permits` and one-entry updates, `ClaimBy`, the final screen without a baseline, the bounded shutdown wait, teardown; interim rule: a changed screen means `resync`, no `rows` | 13 unit, 4 integration | 21 (M-a..M-e, M-o..M-t, M-v, M-w, M-y, M-aa..M-af, M-ah) |
| 2b-2 | [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md) | row hashing, the look, diff and encode, deferral, 4 MiB case, rotation, `rows` frames, final rows, blank baseline for a new pane; replaces the interim rule | 10 unit, 8 integration, 5 fixtures | 13 (M-f..M-n, M-u, M-x, M-z, M-aj) |

Dependency order: A1b-2a, then 2b-1, then 2b-2. Neither child is dispatched until its intents are approved.
