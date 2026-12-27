# dr-drill-publish cannot retry a failed metrics push: the rerun refuses because the result is already committed

**Status:** LANDED — `7d401bbd`, `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md`, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; Neon classifies) — after one failed push the drill alerts read a stale drill until the next monthly drill (`DRDrillStale` keeps firing on a passed drill); workaround: push the metrics by hand from the M4
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Failed metrics push cannot be retried and leaves stale alerts; workaround is pushing metrics manually."
**Introduced by:** pre-existing (`bin/dr-drill-publish`: commit before push, and the `result already exists` refusal)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** docs/bugs/2026-12-08-dr-drill-alerts-silent-when-pushgateway-loses-series.md (exact-slug pass) — read, different root cause (the gateway losing series it had); docs/bugs/2026-11-04-dr-drill-publish-opaque-m2-ssh-auth-failure.md — read, different step (ssh to the M2). Similarity pass not run (embeddings credential rc 36).

## What happened

The 2026-12-08 drill passed on the M2 and its result was committed to `k3dm-hub-data` `results` as `bdcb7f22`
(2026-12-08T23:53:37Z, `drill: 20261208T234627Z`). Claude read the hub Pushgateway from the M4 at 2026-12-09T01:01Z:
healthy (`/-/healthy` 200), 46 groups, the oldest pushed 2026-11-30T02:48Z (so no restart since the publish), and no
`job="k3dm-dr-drill"` group at all. So the metrics push itself failed after the commit; the operator did not see the
output. On the M2, `localhost:19094` does not answer (curl 000); on the M4 it does, so a publish run on the M2, or on
the M4 while the tunnel was down, fails exactly this way.

`bin/dr-drill-publish:53` commits and pushes the result, then `:61` pushes the metrics and exits 1 on failure. A rerun
stops at `:51` (`result already exists: <stamp>`) before it reaches the metrics push, so there is no way to retry it.

## Workaround applied (2026-12-09, operator: "can you push drill metrics?")

Claude fetched `results/20261208T234627Z.json` from `k3dm-hub-data` `results`, built the metrics with the same
commands as `bin/dr-drill-publish:57-60`, and pushed them from the M4 to `localhost:19094/metrics/job/k3dm-dr-drill`
(curl rc 0). The gateway then served `k3dm_dr_drill_success 1`, `last_run_timestamp_seconds 1796773587`, RTO 625 s,
RPO 43464 s, and `check_ok` 1 for V0-V7 and V9.

## Fix direction (for triage)

- When the result already exists and is byte-identical, skip the commit and still push the metrics (idempotent rerun).
- Refuse up front when `PUSHGATEWAY_URL` does not answer `/-/healthy`, before committing anything.
