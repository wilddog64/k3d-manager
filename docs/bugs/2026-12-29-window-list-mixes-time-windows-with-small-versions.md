# The Window list of the agent dashboards mixes 1d, 7d and 30d with small versions

**Status:** LIVE-VERIFIED — `352f0d23` on `k3d-manager-v1.52.1`, 2026-12-29 (Claude; 319 tests pass, the new assertions are red on the code before)
**Live evidence:** 2026-12-29 · run window-list-hub-20261229 · env hub-m5 · scenario operator-sees-the-time-windows-first · commit 055df245 · proves fix
**Live evidence detail:** The operator saw the new order on the live dashboard of the hub.
**Fix commit:** 352f0d23
**Priority:** P3 (cosmetic: the order is wrong, every option still works)
**Introduced by:** `210f4ea5`
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-11-07-dispatch-window-variable-sorts-versions-alphabetically.md (exact identifier `k3dm_dispatch_window_order`) — read, different root cause: that fix brought the number that is now used twice
**Triage:** patch → v1.52.1 (operator, 2026-12-29: "yes, and that's exactly what I want")
**Branch:** k3d-manager-v1.52.1

## What happened

Operator, 2026-12-29, Agent Dispatch dashboard: the list read `v0.0.5, v0.0.4, 1d, v0.0.3, 7d, v0.0.2, v0.0.1, 30d`.

The list is sorted by `k3dm_dispatch_window_order`. The time windows had the numbers 3, 2 and 1. `v0.0.3`, `v0.0.2`
and `v0.0.1` have the same numbers (`major*1000000 + minor*1000 + patch`). Read from the hub's Prometheus on the same
day: `1d 3`, `v0.0.3 3`, `7d 2`, `v0.0.2 2`, `v0.0.1 1`, `30d 1`. The numbers were free when they were chosen: the
small projects came later.

## Fix

The time windows get numbers above every version, so they are the first three entries. This replaces the place at the
end that was chosen on 2026-11-07: the list has about 65 entries now.

## Not in this fix

A version alone does not name a project. In the ledger `v0.0.5` holds 10 tasks of tw-stock-demo and 7 of t-rex, and
`v0.0.4` holds four projects. The panels add them together. That is an own plan: see the row in `docs/ideas.md`.

## Live check

After the next push of the exporter the list on Agent Dispatch and Agent Cost starts with `1d`, `7d`, `30d`, then
`v1.52.1`.
