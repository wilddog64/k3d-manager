# t-rex v0.0.2 child A1b-2b-1 — subscribe, resync, final screen (SPLIT in rev 7)

**Status:** SPLIT — 2026-12-12 (rev 7). Rev 6 of this spec (one child, 648 production lines added and 67 removed against `05324821`) was cut into two children by Claude's decision (accepted by the coordinator, not yet put to the operator), because the shutdown, subscribe and updater work is correct alone and the final screen is a separate behaviour that can land later. This file is history; the work is in the two children. The rev 6 text is in the scratchpad backup `r6-2b1.bak` and in git history.
**Waiting on:** operator decision
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Split from:** [`t-rex-v0.0.2-child-a1b2b-live-updates.md`](t-rex-v0.0.2-child-a1b2b-live-updates.md) (SPLIT; history)

| Child | Spec | What it adds | Production lines (vs `05324821`, `src/server/session.rs`) |
|---|---|---|---|
| 2b-1a | [`t-rex-v0.0.2-child-a1b2b1a-subscribe-shutdown.md`](t-rex-v0.0.2-child-a1b2b1a-subscribe-shutdown.md) | `subscribe`, `resync`, the updater, `Permits`, `ClaimBy`, announcement of ended panes, `SHUTDOWN_DRAIN` and `bye` only when everything was reported, `T_REX_SERVE_DRAIN_MS`; a pane with no baseline reports `pane_exited` without a final screen | 577 added, 47 removed (net 530, above 420) |
| 2b-1b | [`t-rex-v0.0.2-child-a1b2b1b-final-screen.md`](t-rex-v0.0.2-child-a1b2b1b-final-screen.md) | the final screen (OQ1, F), `reader_done` and the reader's quiet-poll rule, `resize_checked`, the snapshot decided under the sequencing lock | 75 added, 24 removed over 2b-1a (net 51) |

Open: OQ2 (how long shutdown may wait for a slow client that is still receiving; 30 s proposed) is in 2b-1a.
