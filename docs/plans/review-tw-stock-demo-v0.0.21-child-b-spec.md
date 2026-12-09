# Blind review brief — tw-stock-demo v0.0.21 child B: demo host undo

**Status:** review brief, 2026-12-09
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (the tw-stock-demo code it changes is at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21`, read only)
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "You can go ahead to write undo spec"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/tw-stock-demo-v0.0.21-child-b-demo-host-undo.md` (rev 3; round 3: check each round-1 and round-2 finding is resolved and look for new gaps) — deploy record + rollback to the last good git ref, a nightly
`pg_dump` CronJob keeping 7 dumps, a restore that rehearses into a scratch database by default, and a k3s datastore copy
before a bootstrap re-run. Risk: medium (customer-facing host, database restore). Context: child A spec
`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` and the landed code in tw-stock-demo `deploy/demo-host/`.

## Files

| File | Change |
|---|---|
| `docs/plans/tw-stock-demo-v0.0.21-child-b-demo-host-undo.md` | read only (review this) |
| tw-stock-demo `deploy/demo-host/*`, `deploy/postgres.yaml`, `tests/test_demo_host.py` | read only (context) |

## Questions

1. **Does rollback really undo?** Can a rollback leave the host in a mixed state (e.g. ConfigMap generator hash names,
   removed resources that the older ref does not delete, schema changes the older app cannot read, a backfill Job left
   behind)? Is "workloads only, data stays" safe, and is the record update ordering correct on every failure path?
2. **Backup and restore:** correct and safe with the deployer's rights (no secrets read, no exec)? Retention logic, partial
   dumps, concurrent runs, PVC on a single node (same disk as the data: is that acceptable for this stage?), restore while
   Grafana or the CronJob runs, `--clean` semantics, the scratch-database drill's comparison.
3. **Datastore copy:** stopping k3s inside `install_host`, token handling, retention, failure if the copy fails midway.
4. **Security:** any new path for secrets to reach logs/args/ConfigMaps; anything that weakens child A (PSA, RBAC, netpol).
5. **Acceptance:** each `must_not` red on pre-fix with a named mutant; intents true to the checks; missing tests; Files and
   Contract readers complete.

## Output

Findings tagged `BLOCKING | SHOULD FIX | NIT` with section and a one-line fix; verdict `READY`, `READY WITH FIXES` or
`NEEDS REWORK`.
