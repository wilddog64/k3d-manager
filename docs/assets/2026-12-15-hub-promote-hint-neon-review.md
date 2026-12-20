# Neon blind review of the hub-promote hint fix (2026-12-15, gemini-4-neon-medium, review-hub-promote-hint-neon)

**Verdict: NOT READY**

Four blocking issues must be resolved before dispatch (uncovered cluster/host paths that would falsely print "nothing to apply", fail-open marker handling, a missing fixture copy in `hub_promote.bats`, and a bash 3.2 gate conflict).

---

### Blocking

1. **Paths that require a manual cluster or hub-host step would be reported as "nothing to apply"** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:31,40-44`)
   - `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl` — applied by `make platform-ops` via `deploy_argocd_platform_ops` → `_argocd_platform_ops_rotators` → `_ldap_deploy_password_rotator` (`scripts/plugins/argocd.sh:2042,2166`, `scripts/plugins/ldap.sh:917`), outside `scripts/etc/argocd/platform-ops/`.
   - `scripts/etc/prometheus/rules/public-endpoint-probes.yaml` — explicitly excluded from ArgoCD auto-sync (`scripts/etc/argocd/applicationsets/prometheus-rules-hub.yaml:35`); requires `make prometheus-rules` (`Makefile:1539-1545`, `docs/howto/public-endpoint-alerts.md:13`).
   - `scripts/etc/prometheus/alertmanager.yaml.tmpl` — not synced by ArgoCD; requires `make alertmanager-config` (`Makefile:1548-1549`, `scripts/plugins/observability.sh:127-149`).
   - `scripts/etc/observability/istio.yaml` — applied directly by `make observability` (`scripts/plugins/observability.sh:82-86`), not synced by any ApplicationSet.
   - Hub-host steps handled by `bin/k3dm-hub-deploy` but omitted by the hint:
     - `scripts/etc/launchd/com.k3d-manager.*.plist.tmpl` — reinstalled by `bin/k3dm-hub-deploy:225-258`.
     - `bin/k3dm-cloud-bridge` and `scripts/lib/hermes/` — watched for `make restart-webhook` by `bin/k3dm-hub-deploy:312,363`, whereas `scripts/etc/machine/deploy-paths.tsv:3-4` only lists `scripts/lib/webhook/` and `bin/k3dm-webhook`.
   - **Fix:** Add rows to `scripts/etc/machine/deploy-paths.tsv` (and matching hint lines in `print_next_steps`) for every cluster step above:
     - `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl` → `platform-ops`
     - `scripts/etc/prometheus/rules/public-endpoint-probes.yaml` → `prometheus-rules` (`next: make prometheus-rules`)
     - `scripts/etc/prometheus/alertmanager.yaml.tmpl` → `alertmanager-config` (`next: make alertmanager-config`)
     - `scripts/etc/observability/istio.yaml` → `observability` (`next: make observability`)
     - `scripts/etc/launchd/` → `launchd-reinstall` (`note: launchd templates changed; use make hub-deploy or reinstall the affected LaunchAgent`)
     - For `bin/k3dm-cloud-bridge` and `scripts/lib/hermes/`: add them under a separate step name (e.g. `agent-restart`) rather than `webhook-restart` if you want `bin/k3dm-repo-sync:476` to remain completely untouched, or confirm that `repo-sync` should also flag `webhook-restart` for them.

2. **Unreadable/corrupt or missing `deployed-platform-ops` marker fails open to `$old` and can print "nothing to apply"** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:34-35`)
   - The spec says to use `$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops` "when it is readable and is 40 or 64 hex; otherwise `$old`."
   - If the marker file **exists** (`-e`) but is unreadable (permissions) or corrupt/truncated (not 40/64 hex), silently falling back to `$old` hides any unapplied earlier `platform-ops` change and can print `nothing to apply`, violating S3, N1, N2, and What NOT to do ("Do not print 'nothing to apply' when any comparison failed").
   - If the marker file is **missing** — which happens whenever `make hub-promote` is run from a non-hub machine like m4 (`Makefile:584-585` has no `k3dm-require-role hub`, unlike `Makefile:1521`) or on the hub before the first `make platform-ops` (where `bin/k3dm-repo-sync:489-490` reports `deploy_unknown`, not clean) — falling back to `$old` silently assumes `$old` was already applied on the hub.
   - **Fix:**
     - If the marker exists (`-e`) and is unreadable or fails the 40/64-hex check, treat it as a comparison failure (fall back to the full sequence, never `$old`).
     - If the marker is absent, either treat `platform-ops` state as unknown (consistent with `bin/k3dm-repo-sync:489-490`, naming `make platform-ops` or the full sequence), or — if comparing against `$old` on non-hub machines is desired — explicitly state in the output that no local `deployed-platform-ops` marker was found so the operator knows earlier unapplied promotes were not checked. (Note: when the marker IS valid and newer than `$old` after a rollback, or on another branch still in local git, `git diff --no-renames --name-only <marker> "$new"` compares the last-applied tree to `$new` directly, which is semantically right; if the marker SHA is missing locally, `git diff` fails into the full sequence.)

3. **`hub_promote.bats` `setup()` does not copy `deploy-paths.tsv` into `$WORK`** (`scripts/tests/bin/hub_promote.bats:32-37`, `docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:54-62,75-91`)
   - `setup()` never creates `$WORK/scripts/etc/machine` or copies `$REPO/scripts/etc/machine/deploy-paths.tsv`. Because `print_next_steps` reads `$REPO_ROOT/scripts/etc/machine/deploy-paths.tsv` and treats a missing table as a diff failure, H-1, H-2, H-3, H-4, and H-6 will all hit the fallback path against the existing fixture.
   - **Fix:** Specify in `## Files` / `## Tests` that `setup()` in `scripts/tests/bin/hub_promote.bats:32-37` must add `mkdir -p "$WORK/scripts/etc/machine"` and `cp "$REPO/scripts/etc/machine/deploy-paths.tsv" "$WORK/scripts/etc/machine/deploy-paths.tsv"` (the existing `git add Makefile scripts bin .fixture-root` at line 159 will include it in the initial commit).

4. **`E1` bash 3.2 shim gate cannot run all of `hub_promote.bats` as written** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:129`)
   - `bin/k3dm-hub-promote:234,251,301,424` uses `mapfile -t` (Bash 4+) and `scripts/tests/bin/hub_promote.bats:206` uses `[[ ! -v $name ]]` (Bash 4.2+), so running the full file under a bash 3.2 shim will fail on pre-existing tests.
   - **Fix:** Narrow the bash 3.2 shim command in `E1` to `--filter '^hint:'`, and state explicitly in `## Change` that `print_next_steps` must be bash 3.2 compatible (no `declare -A`, no `mapfile`, guard empty array expansions under `set -u`).

---

### Should

1. **Empty or malformed `deploy-paths.tsv` can silently print "nothing to apply"** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:38`)
   - Only "missing or unreadable" is treated as a diff failure. A readable but empty, comment-only, or space-delimited table yields 0 mappings, matches 0 paths, and prints `nothing to apply`.
   - **Fix:** Require at least one valid `prefix<TAB>step` row (and specifically at least one `appsets-reapply` and one `platform-ops` row) or treat the table as unreadable → full sequence.

2. **Webhook-only promote output contradicts Acceptance `S2`** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:42-44,114`)
   - Line 44 says "If nothing matched: `next: nothing to apply on the cluster...`". If only `webhook-restart` matched, literal "nothing matched" is false, so no `next:` line would be printed — contradicting `S2` ("A promote that changes no ApplicationSet or platform-ops manifest says nothing to apply and offers appsets-check as optional and read-only").
   - **Fix:** Change line 44 from "If nothing matched" to "If no cluster step (`appsets-reapply`, `platform-ops`, etc.) matched", printing any `note:` lines alongside it.

3. **Bootstrap (`$old` all zeros) output format and precedence over marker are ambiguous** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:36`)
   - "every step is named (the full sequence below)" is ambiguous between lines 40-43 (which require `<up to 3 paths>` and `<base7>`) and the single-line fallback on line 46.
   - **Fix:** Specify the exact line for all-zero `$old` (e.g. `[hub-promote] next: bootstrap promote; run the full sequence: make appsets-reapply, make appsets-check, make platform-ops`) and state that this check runs before reading the marker and skips `git diff`.

4. **`<base7>` in "nothing to apply" and "could not compare" is ambiguous when `marker != old`** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:44,46`)
   - `appsets-reapply` compares against `$old` while `platform-ops` compares against the marker, so a single `<base7>` is inaccurate when they differ.
   - **Fix:** On line 44, print `<old7>` when `marker == old`, otherwise name both bases (`applicationsets since <old7>, platform-ops since <marker7>`); on line 46, print the specific base SHA whose `git diff` failed (or `<old7>` on table failure).

5. **Pre-fix red claim for H-2 and H-4 is wrong, and key failure paths lack tests** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:82-94,120-121`)
   - Pre-fix `bin/k3dm-hub-promote:439` prints `[hub-promote] next: make appsets-check, then make platform-ops`, which does **not** match H-2 (`next: make platform-ops`, the changed path, `then: make appsets-check`) or H-4 (`next: make platform-ops`, marker short SHA, and the `nothing to apply` positive control). Both H-2 and H-4 are red on pre-fix, not green.
   - H-3 does not assert `then: make appsets-check` (required by line 43).
   - No test covers a missing/unreadable `deploy-paths.tsv`, corrupt/unreadable marker, bootstrap all-zero `$old`, or `webhook-restart` (`note:` + `nothing to apply`).
   - All four named mutants (M-a..M-d) are caught by their named tests once `setup()` copies `deploy-paths.tsv`.
   - **Fix:** Update lines 92-94 and `N1` (`pre_fix_red: true`, noting that only the bare `make platform-ops` substring existed pre-fix); add `then: make appsets-check` to H-3; add test cases for missing/malformed table, corrupt marker, and bootstrap.

---

### Nit

1. **Guard `git_cmd diff` under `set -euo pipefail`** (`bin/k3dm-hub-promote:2,19`, `docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:45-47`): Call `git_cmd diff` inside `if ! diff_out="$(...)"; then ...` so a diff failure never exits the script non-zero (violating S3).
2. **H-4 positive control cannot re-promote the same commit** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:86-87`, `bin/k3dm-hub-promote:413-416`): Promoting an already-promoted SHA hits the no-op early exit (`already at $new; nothing to promote`). Make the positive control promote a second docs-only commit (or reset `deploy/hub` to `$old`).
3. **`docs/howto/hub-promote.md` line range** (`docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md:49,61`): The fenced two-command block ends at line 106, not 105.

---

### Direct answers to review questions 4 (confirmed inert)

- **Q4 (`deploy-paths.tsv` inertness):** Confirmed inert. `bin/k3dm-repo-sync:474-476` is the only code reader and filters strictly by `if step == "webhook-restart"`; `scripts/tests/bin/repo_sync.bats:139` and `scripts/tests/bin/repo_sync_promote_backlog.bats:74` only copy the file without asserting its contents or row count. Adding `appsets-reapply` (or any non-`webhook-restart` step) has zero effect on `k3dm-repo-sync` or its tests.

---

**Files changed:** none (read-only blind review).
