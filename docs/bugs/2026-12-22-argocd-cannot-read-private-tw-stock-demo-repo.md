# Bug: the hub ArgoCD cannot read `tw-stock-demo` since the repo is private

**Status:** OPEN — captured 2026-12-22 (Claude), found after the promote of `4f5f677`; not caused by it
**Priority:** P2 (proposed): the demo keeps its last deployed objects, but ArgoCD cannot update or repair them
**Severity:** Medium
**Introduced by:** the change of `wilddog64/tw-stock-demo` from public to private (date unknown, before 2026-12-21)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-22
**Prior art:** none found by exact slug and text search in `docs/bugs/` and `docs/issues/`; `make find-similar-docs` not available (no embeddings credential in this session)

## Symptom (m5, 2026-12-22 14:26 PST, read-only)

`hub-tw-stock-demo` is `Unknown` / `Healthy`; all 12 objects are `Unknown`; the other 30 Applications are `Synced` / `Healthy`.
`ComparisonError` since 2026-12-21T01:05:25Z: `git fetch origin --tags --force --prune` failed: `could not read Username for 'https://github.com': terminal prompts disabled`.

## Cause

Source 1 of 2 is `https://github.com/wilddog64/tw-stock-demo`. `gh repo view` says PRIVATE. The `cicd` namespace has two `cluster` secrets and no `repository` secret,
so ArgoCD reads GitHub without a login. `docs/howto/tw-stock-demo-hub.md:3` still says "public".

## Effect

- A changed object in `stock-demo` is not repaired, and a new pin is not deployed.
- An `Unknown` app can hide a later, real problem.
- Not checked: if `make hub-deploy` stops on this state when it applies the ApplicationSets again (today it skipped that step).

## Operator's rule

Operator, 2026-12-22: "the tw-stock-demo on hub is non-realtime version and it should not have any key". So the hub copy stays, and it gets no KGI key and no GitHub key.

Checked the same day on the m5 (names only): namespace `stock-demo` has one Secret, `stock-demo-pg` (two local database passwords), and no workload names a KGI or GitHub key.
`stock-demo-daily` completed on its last three runs (newest 2026-12-22 12:30 UTC). The pin is v0.0.20 (`945593d3`).

## Decision

Operator, 2026-12-22: "we can remove that demo but keep the code". The demo leaves the hub. The `tw-stock-demo` repo and the copy on the KGI VM do not change.
The k3d-manager files for the demo stay in git, but nothing installs them.

## Fix

**Part A, code (k3d-manager, one small dispatch).** `argocd.sh:1507` and `k3s-oci.sh:684` apply every `scripts/etc/argocd/applicationsets/*.yaml`, so the file must leave that folder:

1. Move `applicationsets/tw-stock-demo.yaml` to `scripts/etc/argocd/disabled/tw-stock-demo.yaml`.
2. Remove the call of `_argocd_seed_stock_demo_postgres` from the bootstrap (`argocd.sh:1322-1323`). The function and `deploy_tw_stock_demo_prereqs` stay.
3. The two bats files read the new path; the test "bootstrap seeds stock-demo ..." becomes "bootstrap does not seed stock-demo". New test: no file in `applicationsets/` names `stock-demo`.
4. `docs/howto/tw-stock-demo-hub.md`: "removed from the hub", the reason, and how to install it again.

**Part B, live (operator runs, after part A is promoted; otherwise a later apply installs the demo again).**

1. Save the database: `pg_dump` to a file with mode 600 on the m5. The disk of the database has the policy `Delete`: after step 3 the data is gone.
2. Delete the ApplicationSet, then prove that the Application is gone.
3. Delete namespace `stock-demo`, then the ExternalSecret and the Secret `tw-stock-demo-grafana-datasource` in `monitoring`.
4. Check: no object with `stock-demo` in its name on the hub, all other Applications `Synced` / `Healthy`, Grafana works.

The Vault entry `stock-demo/postgres` and the policy prefix can stay; nothing reads them. Remove them only with an own approval.
Not affected: `trex_projects.py:367` reads namespace `stock-demo` on the KGI VM, not on the hub.
