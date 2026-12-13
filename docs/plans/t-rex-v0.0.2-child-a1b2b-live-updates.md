# t-rex v0.0.2 child A1b-2b - live screen updates (SPLIT, rev 8)

**Status:** SPLIT - 2026-12-12 (rev 8). History: rev 3.3 was cut into two children, then rev 6/7 into 2b-1a and 2b-1b; after Astra's rev 7 review (B1 to B4) the coordinator ruled one reporter per attachment, and the work is now three children below. This file is a pointer and history.
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Split from:** [`t-rex-v0.0.2-child-a1b2-live-updates.md`](t-rex-v0.0.2-child-a1b2-live-updates.md) (SPLIT; history). Sibling that landed first: [`t-rex-v0.0.2-child-a1b2a-exit-ownership.md`](t-rex-v0.0.2-child-a1b2a-exit-ownership.md) (LANDED `05324821`)

| Child | Spec | What it adds | Production lines against `05324821` (net) |
|---|---|---|---|
| 2b-1a | [`t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-reporter-shutdown.md) | one reporter per attachment replaces 2a's claims; fixes the stranded exit on a plain attachment; one bounded shutdown (`SHUTDOWN_DRAIN`, `T_REX_SERVE_DRAIN_MS`); the model in `tests/model/` | +216 / -206 (net 10) |
| 2b-1b | [`t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md`](t-rex-v0.0.2-child-a1b2b1b-subscribe-resync.md) | `subscribe`, `subscribed`, `resync`, the interim rule, baselines | +383 / -243 cumulative (net 140) |
| 2b-1c | [`t-rex-v0.0.2-child-a1b2b1c-final-screen.md`](t-rex-v0.0.2-child-a1b2b1c-final-screen.md) | the final screen (OQ1, F), `reader_done`, the reader rule, `resize_checked` | +509 / -257 cumulative (net 252; rev 7 was net 581) |
| 2b-2 | [`t-rex-v0.0.2-child-a1b2b2-rows.md`](t-rex-v0.0.2-child-a1b2b2-rows.md) | rows; PARKED and STALE: written against rev 7's updater, must be re-based on the reporter before review; writes the one README line for the whole feature | not re-measured |

Dependency order: 2a (landed), 2b-1a, 2b-1b, 2b-1c, 2b-2. No child is dispatched until its intents are approved. One open question, OQ2 (how long shutdown may wait for a slow client; 30 s proposed, the operator's number), is in 2b-1a. The three-way cut is Claude's decision, not yet put to the operator.

README exception text for the parent (coordinator to record): "README exception (coordinator, 2026-12-12): A1b-2b-1a, A1b-2b-1b and A1b-2b-1c add server behaviour and protocol features with no command-line surface and write no README line. The rows child (A1b-2b-2) writes one README line for the whole live-updates feature."
