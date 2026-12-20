# Neon's blind review of the Argo CD field conflict fix, rev 1 (2026-12-19)

Model `gemini-4-neon-medium`, dispatch `review-argocd-field-conflicts-neon`. Claude's decision: findings 1-4 and 7-9 folded into rev 2; 5 filed as its own bug; 6 answered in rev 2 (the file stays, the check covers it).

**Verdict: READY WITH FIXES**

### Findings

#### BLOCKING

1. **Trial-apply command omits flags that diverge from `helm upgrade` and passes incompatible flags**
   - **Location:** 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L45, argocd.sh #L518-L555, trial.sh #L40
   - **Issue:**
     - Spec says "render with the same arguments as the real upgrade" and pipes to `kubectl apply --server-side --dry-run=server --field-manager=helm -f -`.
     - Missing `-n "$namespace"` on `kubectl apply`: any rendered namespaced resource that omits `metadata.namespace` will dry-run against `default` instead of `cicd`, missing real conflicts.
     - Missing `--no-hooks` on `helm template` (used in `trial.sh:40` but dropped in the spec): hook Jobs (e.g., `redis-secret-init` with `before-hook-creation`) will be dry-run applied and can fail with false-positive immutable-field/conflict errors that `helm upgrade` never hits.
     - Missing `--is-upgrade` on `helm template`: defaults to `.Release.IsInstall=true`, which can render differently from `helm upgrade`.
     - Missing conditional `--api-versions monitoring.coreos.com/v1` (gated on `kubectl get crd servicemonitors.monitoring.coreos.com`): `helm template` offline does not render `ServiceMonitor`s, so the trial apply will **miss** any `ServiceMonitor` conflict that `helm upgrade` hits on a cluster with Prometheus Operator (see also finding 5).
     - `_argocd_helm_deploy_release` passes `--create-namespace`, `--install`, and `--reset-values`, which `helm template` rejects.
   - **Smallest fix:** Specify the exact trial-apply invocation in Part B item 1: render with `_helm template "$release" "$ARGOCD_HELM_CHART_REF" -n "$namespace" --version "$target" --is-upgrade --no-hooks` plus the shared `--set-string` and `--values "$values_file"` args and conditional `--api-versions monitoring.coreos.com/v1` (when the CRD exists), and apply with `_kubectl --no-exit -n "$namespace" apply --server-side --dry-run=server --field-manager=helm -f -`.

2. **Repairing a `failed` release still uses the `failed` revision for `revision`, `metadata.json`, postcheck rollback hints, and `previous` chart version**
   - **Location:** 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L46-L47, argocd.sh #L434-L439, argocd.sh #L463, argocd.sh #L483-L498
   - **Issue:**
     - `argocd.sh:439` sets `revision` from `helm status` (`.version`), which is the `failed` revision (e.g., `5`), not the last `deployed` revision (`4`). Item 3 mentions the last `deployed` revision only for the Helm-error rollback hint, leaving `metadata.json` (`:463`) and all three postcheck rollback hints (`:483, :488, :498`) pointing at the `failed` revision.
     - `argocd.sh:436-438` reads `previous` from `helm list` (the latest/`failed` revision's chart). If a failed attempt used a higher chart version than the last `deployed` revision, repairing to an intermediate version is wrongly refused as a downgrade.
     - Spec does not explicitly state that `pending-install`, `pending-upgrade`, `pending-rollback`, `uninstalling`, `uninstalled`, `superseded`, `unknown` (in `helm status` or any `pending-*`/`uninstalling` entry in `helm history`) and `helm history` failure/empty JSON must still be refused.
   - **Smallest fix:** In Part B item 2, resolve `revision` (and `previous` chart version) from the latest `deployed` entry in `helm history "$release" -n "$namespace" -o json`, refuse if `helm history` fails, if no earlier `deployed` entry exists, or if current status is anything other than `deployed`/`failed` (or if any history entry is `pending-*`/`uninstalling`).

3. **Pipeline error handling and values rendering in the trial apply**
   - **Location:** 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L45, argocd.sh #L527-L530, trial.sh #L24
   - **Issue:**
     - Piping `_helm template ... | _kubectl apply ...` without checking `helm template`'s exit code separately (or `set -o pipefail` + non-empty check) silently swallows a `helm template` failure as an empty apply when `pipefail` is off (such as when BATS sources `argocd.sh`).
     - `trial.sh:24` ran `envsubst < values.yaml.tmpl` without the explicit allowlist from `argocd.sh:528`, which strips `$oidc` from `clientSecret: $oidc.keycloak.clientSecret`. If the trial apply duplicates rendering without the exact allowlist, it will corrupt `oidc.config` and cause a false conflict on `argocd-cm`.
     - `argocd.sh:527` uses predictable `${TMPDIR:-/tmp}/argocd-values-${RANDOM}.yaml` without `mktemp`/`0600`/`trap` cleanup. Also, rendered chart YAML (which contains `Secret` manifests) must never be printed on error or saved under `$snapshot`.
   - **Smallest fix:** Extract a shared values-rendering helper using `mktemp` (`chmod 600`, `trap` cleanup) and the exact `argocd.sh:528` `envsubst` allowlist; run `_helm template` into a `0600` temp file (cleaned up on return), verify rc=0 and non-empty output, then feed it to `kubectl apply --server-side --dry-run=server` printing only `kubectl`'s stderr on failure.

4. **Existing `--dry-run` test breaks and critical acceptance tests are missing**
   - **Location:** argocd_upgrade.bats #L85-L92, 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L58-L88
   - **Issue:**
     - `argocd_upgrade.bats:89` asserts `grep -E 'helm upgrade|kubectl .*apply' "$CALLS"` fails during `--dry-run`. Once `--dry-run` runs `kubectl apply --server-side --dry-run=server`, this existing test will fail and must be explicitly updated (without weakening: assert no `kubectl apply` *without* `--dry-run=server`, and assert the server dry-run apply ran).
     - Missing test for the exact hub repair condition (`status=failed` with `target == previous` and `wanted == running`) proving `already at` (`argocd.sh:455`) does **not** short-circuit.
     - Missing tests for: non-conflict trial-apply failure (`helm template` failing and `kubectl` returning a non-conflict error), `--dry-run` failing on a conflict, `--take-ownership`/`--force` refusal in N3, and refusal of `pending-upgrade` / `uninstalled` / `helm history` failure.
   - **Smallest fix:** Add the `argocd_upgrade.bats:89` update and the missing test cases to the spec's Acceptance / test list.

#### SHOULD

5. **`_argocd_ensure_servicemonitors` still uses client-side `kubectl apply -f -`**
   - **Location:** argocd.sh #L557-L600
   - **Issue:** After `helm upgrade` succeeds, `_argocd_ensure_servicemonitors` applies the chart's `ServiceMonitor`s with client-side `kubectl apply -f -` (`kubectl-client-side-apply`). On the next chart version bump, `metadata.labels["helm.sh/chart"]` changes and Helm SSA will conflict with `kubectl-client-side-apply` on every `ServiceMonitor`.
   - **Smallest fix:** Either switch `argocd.sh:599` to `--server-side --field-manager=helm` (matching Helm) or skip `_argocd_ensure_servicemonitors` when `helm upgrade` already rendered them, or file a linked follow-up bug.

6. **`bin/cluster-up` keeping `argocd-cm.yaml` + `kubectl patch` can still re-create the `argocd-cm` SSA conflict on fresh hubs**
   - **Location:** bin/cluster-up #L1587-L1598, 2026-06-29-argocd-helm-ssa-conflict-sso-cm.md #L11-L28, values.yaml.tmpl #L11-L75
   - **Issue:** `values.yaml.tmpl` already defines `configs.cm.url`, `configs.cm.oidc.config`, `accounts.hermes`, and custom health checks. Keeping `kubectl apply -f argocd-cm.yaml` and `kubectl patch configmap argocd-cm` in `bin/cluster-up:1589-1598` gives `kubectl-client-side-apply`/`kubectl-patch` ownership of `argocd-cm` fields on every fresh hub, risking a recurrence of the 2026-06-29 conflict whenever any key or URL diverges.
   - **Smallest fix:** Either state why `argocd-cm.yaml` must remain and verify zero key drift against `values.yaml.tmpl`, or remove it alongside `argocd-rbac-cm.yaml`.

7. **Live repair Step 2 does not specify how to generate the `argocd-rbac-cm` manifest**
   - **Location:** 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L51-L55
   - **Issue:** Client-side `kubectl apply` uses `last-applied-configuration`; an ad-hoc manifest that omits a label/key from the old `argocd-rbac-cm.yaml` will delete it, and any newline or `envsubst` mismatch will still conflict. Also, Step 1 assumes `shopping-cart-infra` is already fast-forwarded on m5.
   - **Smallest fix:** Specify rendering `ConfigMap/argocd-rbac-cm` directly from `helm template` (using the allowlisted `values.yaml.tmpl`) and piping to `kubectl apply -n cicd -f -`, and state explicitly that `shopping-cart-infra` is pulled on m5 before Step 1.

8. **Part A is absent from `## Acceptance` and its cross-repo test needs offline CI behavior defined**
   - **Location:** 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L40, 2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md #L58-L88
   - **Issue:** Part A item 4 ("compares the two labels in the External Secret with the chart's when the other checkout is present") is not in `## Acceptance`, does not say how it reads "the chart's" labels offline in CI (where `argo/argo-cd` may not be cached), and does not define behavior when `shopping-cart-infra` is absent (avoiding a silent skip).
   - **Smallest fix:** Add Part A to `## Acceptance` and compare `argocd/config/argocd-secret.yaml` against explicit expected constants (`app.kubernetes.io/instance: argocd`, `app.kubernetes.io/component: server`) when the sibling checkout exists (with a clear CI-only guard).

9. **Postcheck baseline after a prior `failed` release**
   - **Location:** argocd.sh #L461, argocd.sh #L496
   - **Issue:** `before.json` snapshots Applications *after* the prior failed upgrade; postcheck only fails on apps that were `Synced`+`Healthy` in `before.json` and worsened, so pre-existing degradation from the failed upgrade is not flagged.
   - **Smallest fix:** Note this limitation in the spec (or print any non-`Synced`/non-`Healthy` apps when repairing from `failed`).

---

### Summary of the 6 review questions

1. **Trial-apply fidelity:** Misses `ServiceMonitor` conflicts (missing conditional `--api-versions monitoring.coreos.com/v1`), misses `cicd` conflicts on resources without explicit `metadata.namespace` (missing `-n "$namespace"`), and can false-positive on hook Jobs (missing `--no-hooks`); also needs `--is-upgrade` and must omit `--install`/`--reset-values`/`--create-namespace`. Field manager `helm` and omitting `--include-crds` match Helm v4.3.3. (Blocking #1)
2. **Secret leakage:** `values.yaml.tmpl` has no plaintext secrets (`$oidc.keycloak.clientSecret` is a literal reference, provided the allowlisted `envsubst` is preserved) and Kubernetes SSA conflict errors only print field paths and managers. Still, rendered manifests must not be printed on error or saved in `$snapshot`, and temp files should use `mktemp` + `0600` + `trap` cleanup. (Blocking #3)
3. **Failed states to refuse:** Must still refuse `pending-*`, `uninstalling`, `uninstalled`, `superseded`, `unknown` (in `helm status` or `pending-*`/`uninstalling` in `helm history`), `failed` with no earlier `deployed` revision, and `helm history` errors. Also `revision` and `previous` must come from the last `deployed` revision, not the `failed` one. (Blocking #2)
4. **Fresh hub (`cluster-up`) & other readers/writers:** Yes, a fresh hub still gets the full RBAC policy (including Hermes) and OIDC login via `deploy_argocd` (`bin/cluster-up:652` -> `values.yaml.tmpl:11-146`). No other script or test in `k3d-manager` references `argocd-rbac-cm.yaml`; `argocd-secret.yaml` is also applied by `scripts/plugins/hub_recovery.sh:172-178` and checked by `bin/hub-new:57,144`, so fixing it in `shopping-cart-infra` covers all paths. `bin/cluster-up:1603` and `argocd-credential-rotator.yaml:123,135` only patch `.data`/`.stringData`, not labels. `argocd-cm.yaml` + `kubectl patch` in `bin/cluster-up:1589-1598` remain a residual conflict risk. (Should #6)
5. **Live repair order & ESO re-sync:** Safe. Once Step 1 applies the corrected ExternalSecret and ESO updates the two labels to `argocd`/`server`, any subsequent ESO refresh between steps writes the same values idempotently without touching `oidc.keycloak.clientSecret` or `admin.password`. Step 2 should render `argocd-rbac-cm` from `helm template` to avoid `last-applied-configuration` drift. (Should #7)
6. **`must_not` red-on-pre-fix & missing tests:** `N1` and `N2` are red on pre-fix code; `N3` is green on pre-fix and relies on mutants (as stated in the spec), though `--take-ownership`/`--force` should be included. `argocd_upgrade.bats:89` breaks under `--dry-run` trial apply, and the `failed` + `already at` repair case is untested. (Blocking #4)

**Changed files:** none (read-only review; `git status --short` clean).
