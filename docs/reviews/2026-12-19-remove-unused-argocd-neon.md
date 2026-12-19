# Neon review: remove the unused ArgoCD from app clusters (rev 1)

**Reviewer:** gemini-4-neon-medium, blind, read-only, 2026-12-19
**Outcome (Claude):** all findings accepted into rev 2. Finding 4 changed: a stale registration is cleaned up first; no finalizer is removed by hand. Finding 7: the alert patterns, dashboard and their guide move to step 2 together.

**Verdict:** **READY WITH FIXES**

### Findings

1. **[Blocking] Live order step 4 omits `--context ubuntu-hostinger -n cicd` on resource names that also exist on the hub**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md]
   - **Issue:** Step 3 runs against `--context k3d-k3d-cluster -n cicd`. Step 4 then says to delete the four leftovers on Hostinger (`argocd-initial-admin-secret`, `argocd-redis`, `grafana-dashboards-acg`, `observability-acg`) without giving an explicit `--context ubuntu-hostinger -n cicd` command. All four names also exist in `cicd` on the hub (`k3d-k3d-cluster`), which is the default context on m5; running delete without `--context ubuntu-hostinger` would break hub ArgoCD and Hostinger observability.
   - **Smallest fix:** Write the exact step 4 commands with `--context ubuntu-hostinger -n cicd` for both `applicationset` and `secret` deletes.

2. **[Blocking] Live order steps 2–3 lack a stop gate for a missing finalizer and a wait before step 4**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md]
   - **Issue:** (a) Step 2 asks to check that `ubuntu-hostinger-platform` has `resources-finalizer.argocd.argoproj.io`, but does not say to stop if it is absent (deleting `platform-helm` without that finalizer deletes only the Application CR and orphans all 49 resources on Hostinger). (b) `kubectl delete applicationset platform-helm` uses background propagation and returns immediately while `ubuntu-hostinger-platform` is still `Terminating`; running step 4 before Hostinger's `argocd-server` pod terminates risks it recreating `argocd-initial-admin-secret`.
   - **Smallest fix:** In step 2, add "missing finalizer: stop." In step 3, require waiting until `Application/ubuntu-hostinger-platform` is gone on `k3d-k3d-cluster` (and no `argocd-*` pods remain in `cicd` on `ubuntu-hostinger`) before step 4.

3. **[Blocking] Wrong line number in `## Files` for `cluster_preflight_pin_guard.bats`**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md] vs [cluster_preflight_pin_guard.bats]
   - **Issue:** `## Files` cites `:13` instead of `:11`. Line 11 is `_cluster_preflight_render_platform_appset() { :; }`; line 13 is `_cluster_preflight_render_observability_appset() { :; }`. Deleting line 13 breaks the test.
   - **Smallest fix:** Change `:13` to `:11` in `## Files`.

4. **[Should] Stale sandbox cluster Secrets on the hub are not addressed in Live order steps 0 and 2**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md]
   - **Issue:** Step 0 checks "no sandbox is running", but a stale sandbox cluster Secret (e.g. `cluster-ubuntu-k3s` with `environment: dev`) can persist on the hub after expiry. While step 2 catches an extra `<sandbox>-platform` Application ("Anything else: stop"), it does not note why or how to clear it: deleting `platform-helm` while an unreachable sandbox Application still carries `resources-finalizer.argocd.argoproj.io` wedges that Application in `Terminating` until the finalizer is stripped.
   - **Smallest fix:** In step 2, add a one-line note that if a stale sandbox Application is present, clean up the stale registration (and strip the unreachable Application's finalizer) before proceeding to step 3.

5. **[Should] Test 2 must require `[ "$status" -eq 0 ]` to catch mutant HA-b**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md], [k3s-hostinger.sh]
   - **Issue:** In `_hostinger_reapply_gitops_applicationsets`, `services-git.yaml` is applied *before* `platform-helm.yaml`. With `platform-helm.yaml` deleted, mutant HA-b (restoring `"platform-helm.yaml"` to the list) writes `services-git` to `rendered-appsets.yaml` and then exits 1 on `[[ ! -f "${appset_path}" ]]` without writing `platform-helm`. If Test 2 omits `[ "$status" -eq 0 ]`, it passes on HA-b.
   - **Smallest fix:** Explicitly state `[ "$status" -eq 0 ]` in Test 2's description.

6. **[Should] Test 5 does not verify removal of `kubectl create namespace cicd --context ubuntu-k3s`**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md], [L120], [cluster-up]
   - **Issue:** Change 5 removes both `kubectl create namespace cicd --context ubuntu-k3s` (`:1044-1045`) and the `argocd-redis` secret block (`:1046-1052`), but Test 5 only asserts `argocd-redis` is absent. Leaving `:1044-1045` behind would still pass Test 5.
   - **Smallest fix:** Extend Test 5 to also assert `create namespace cicd --context ubuntu-k3s` is absent from [bin/cluster-up].

7. **[Should] Missing readers and doc/code drift for `ubuntu-hostinger-platform` alerts/dashboard**
   - **Location:** [2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md], [L96]; [prometheusrule.yaml], [L50]; [grafana-dashboard-argocd.yaml], [L93], [L109]; [argocd_metrics_servicemonitor.bats]
   - **Issue:** `prometheusrule.yaml` and `grafana-dashboard-argocd.yaml` still match `ubuntu-hostinger-(eso|platform)` (benign after deletion — no alert fires when the series disappears — so they are not in the readers table), yet Change 6 removes `ubuntu-hostinger-platform` from [docs/howto/argocd-alerts.md] alone, creating doc/code drift.
   - **Smallest fix:** Add those two manifests to the readers table and either defer `docs/howto/argocd-alerts.md:31` to step 2 with them, or update both manifests + `argocd_metrics_servicemonitor.bats` in step 1.

8. **[Nit] Clarify `argocd.bats:144-168` updates and existing test overlap**
   - **Location:** [argocd.bats], [L438-L460]
   - **Issue:** In `:158`, `KUBECTL_EXIT_CODES=(0 0 0 1)` must also shrink to `(0 0 1)` (and `:144` should check `[ "${#calls[@]}" -eq 3 ]`). Also note that `:438-460` already asserts the three kept labels for remote registrations (so Test 4 duplicates it, which is harmless).
   - **Smallest fix:** Mention `KUBECTL_EXIT_CODES=(0 0 1)` and `[ "${#calls[@]}" -eq 3 ]` in `## Files` for `argocd.bats`.

### Answers to Review Questions

1. **Deletion safety & label retention:** The reason for keeping the three labels in step 1 is right: `_provider_k3s_hostinger_refresh_cluster` ([k3s-hostinger.sh:1301]) calls `register_app_cluster` via `kubectl apply`, which would strip `environment` and trigger an unguarded cascade delete of `ubuntu-hostinger-platform` while the live ApplicationSet still exists. No other code path deletes it; the main live deletion hazard is Finding 1 (missing `--context ubuntu-hostinger` in step 4).
2. **Remaining creators/consumers after step 1:** None in active code. Only the descoped [k3s-oci.sh] still references `platform-helm`; `platform-helm.yaml:34` is the only ApplicationSet targeting `namespace: cicd` on app clusters; every remaining `cicd` reference in [bin/cluster-up] targets `k3d-k3d-cluster`.
3. **Live order & stale sandbox registration:** Needs Findings 1, 2, and 4.
4. **Tests/mutants & unlisted breaking tests:** No unlisted existing test breaks (`cluster_preflight_render.bats` only renders `services-git.yaml`; `appset_values_ref_default.bats` stubs `fixture-preflight-platform` and checks only rendered git refs; `argocd.bats:410,438` and `provider_contract.bats:397` pass because labels stay; `argocd_appset_rollout_stage.bats` loops over remaining manifests). Fix Findings 3, 5, 6, and 8.
5. **Missing files/readers:** Finding 7 (`prometheusrule.yaml`, `grafana-dashboard-argocd.yaml`, `argocd_metrics_servicemonitor.bats`). Harmless preflight leftovers in [bin/cluster-preflight] (`is_platform`), [L194-L198] (`cicd` destination), and [L604] (log text) are fine to defer to step 2.

---

**Files changed:** None (blind, read-only review; `git status --short` is clean).
