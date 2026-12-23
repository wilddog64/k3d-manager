# Bug: the hub ArgoCD cannot read `tw-stock-demo` since the repo is private

**Status:** LIVE-VERIFIED — 2026-12-22: part A `5601bcb8` promoted with `6b9cc7ae`; the operator ran the removal script (part B) on the m5
**Fix commit:** 5601bcb8
**Live evidence:** 2026-12-22 · run td-e2-20261222 · env hub-m5 · scenario stock-demo-removed · commit 5601bcb8 · proves E2
**Live result:** read-only by Claude (TD-E2): no namespace, disk, ApplicationSet, Application or `monitoring` Secret with `stock-demo` in its name; 30 of 30 apps Synced and Healthy; Grafana health `ok`; backup `stock-demo-20261222-152904.dump` on the m5 (75 KB, mode 600)
**Priority:** P2 (proposed): the demo keeps its last deployed objects, but ArgoCD cannot update or repair them
**Severity:** Medium
**Introduced by:** the change of `wilddog64/tw-stock-demo` from public to private (date unknown, before 2026-12-21)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Branch:** k3d-manager-v1.51.1
**Implementer:** Luna (`gpt-6-luna`), part A only; **Verifier:** Claude
**Intent approved:** operator, 2026-12-22
**Intent approval words:** "yes", to "Do you approve check 1 and check 2 for the removal of tw-stock-demo from the hub?" (TD-E1, TD-E2)
**Approval:** operator, 2026-12-22: "yes", to "Do you want me to start the code change that moves the hub demo files to `disabled` in k3d-manager v1.52.0?"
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

Part B is one script on the m5: `~/.local/share/k3d-manager/removals-2026-12-22/remove-stock-demo-from-hub.sh` (tested with a fake `kubectl`, 11 cases).

**Part B, live (operator runs, after part A is promoted; otherwise a later apply installs the demo again).**

1. Save the database: `pg_dump` to a file with mode 600 on the m5. The disk of the database has the policy `Delete`: after step 3 the data is gone.
2. Delete the ApplicationSet, then prove that the Application is gone.
3. Delete namespace `stock-demo`, then the ExternalSecret and the Secret `tw-stock-demo-grafana-datasource` in `monitoring`.
4. Check: no object with `stock-demo` in its name on the hub, all other Applications `Synced` / `Healthy`, Grafana works.

The Vault entry `stock-demo/postgres` and the policy prefix can stay; nothing reads them. Remove them only with an own approval.
Not affected: `trex_projects.py:367` reads namespace `stock-demo` on the KGI VM, not on the hub.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml` | `git mv` to `scripts/etc/argocd/disabled/tw-stock-demo.yaml`, content unchanged |
| `scripts/plugins/argocd.sh` | remove lines 1322-1323 (comment and seed call) and nothing else |
| `scripts/tests/plugins/argocd_tw_stock_demo.bats` | new path in the first test; the bootstrap test becomes `bootstrap does not seed stock-demo and still seeds vectordb before the AppProject`; new test `no ApplicationSet that bootstrap applies installs stock-demo` |
| `scripts/tests/plugins/argocd_tw_stock_demo_appset.bats` | new path |
| `docs/howto/tw-stock-demo-hub.md` | first lines: removed from the hub on the operator's word, why, and how to install it again (move the file back, add the seed call, give ArgoCD a way to read the private repo) |
| `CHANGELOG.md` | one line below `[Unreleased]` |

## Test and worker rules

The new test reads every `applicationsets/*.yaml` and refuses `stock-demo` in any of them. Positive control in the same test: a copy of the folder in `$BATS_TEST_TMPDIR`
with the disabled file added is refused by the same function, and the real folder has more than 0 files.

Worker rules: no cluster, no `kubectl`, no `make` target that applies anything; no change to `vars.sh`, `platform.yaml.tmpl`, `projects.list` or the files in `scripts/etc/argocd/tw-stock-demo/`.

## Contract readers

Grep `stock-demo` over `bin scripts Makefile .github`, 2026-12-22:

| Reader or writer | Changes |
|---|---|
| `argocd.sh:1507`, `argocd.sh:1778`, `k3s-oci.sh:684` (apply every file in the folder) | no code change; they no longer see the file |
| `argocd.sh:1323` (bootstrap, writer of the Vault entry) | removed |
| `argocd.sh:813-862` (`_argocd_seed_stock_demo_postgres`, `deploy_tw_stock_demo_prereqs`) | stay, for an install by hand |
| `platform.yaml.tmpl:30`, `ldap/vars.sh:79` | stay; no effect without the demo |
| `project-places.list:3`, `projects.list:5`, `process_size.py:13`, `trex_projects.py:367,423` | about the repo and the KGI VM; no change |

## Acceptance

```yaml
must:
  - id: M1
    text: The demo ApplicationSet file is kept, unchanged, in scripts/etc/argocd/disabled/.
  - id: M2
    text: After part B, no object of the demo is on the hub and every other Application is Synced and Healthy.
must_not:
  - id: N1
    text: A bootstrap or an apply of all ApplicationSets installs the demo or writes its Vault entry.
    red_on_prefix: both new or changed tests are red on the old code (the file is in applicationsets/ and the seed call is in the bootstrap)
evidence:
  - id: TD-E1
    proves: [M1, N1]
    kind: offline
    how: "both bats files and the other argocd bats files in bash 5 and bash 3.2 on m4; the two tests red on the old code; git shows a 100 percent rename; by Claude"
    intent: "Claude shows with tests that k3d-manager keeps the demo files but no longer installs the demo on the hub."
  - id: TD-E2
    proves: [M2]
    kind: live
    how: "after the promote the operator runs part B on m5; Claude reads the hub before and after"
    intent: "You run the removal on the hub after a backup, and Claude shows that the demo is gone and all other apps are good."
interface:
  - "deploy_tw_stock_demo_prereqs --confirm: unchanged"
```
