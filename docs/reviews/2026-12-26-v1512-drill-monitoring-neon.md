# Blind review by Neon: v1.51.2 spec for the drill and monitoring, rev 1

Reviewer: `gemini-4-neon-medium`, read only, 2026-12-26, at `a48f6a3f`. Links are written as paths; the text is unchanged.

1. **blocking** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L34` (`bin/dr-drill:L111`):
   - **Problem:** Change item 4 instructs taking **only** the second look after the delete in `_dr_drill_teardown` from `0ed20b06`. At HEAD, `_dr_drill_exit_trap` (`bin/dr-drill:111`) runs `_dr_drill_teardown "$rc" || true; exit "$rc"`, which discards teardown's return code and exits `0` when a passing drill leaves the cluster behind. That directly violates `must_not` ("a drill ends with exit 0 or without a message while its cluster is still there").
   - **Fix:** State in Change item 4 that `_dr_drill_exit_trap` must also be taken from `0ed20b06` (capturing `teardown_rc` and propagating it when `rc == 0`), while omitting the lock, `DR_DRILL_UNATTENDED`, `ERROR:` prefixes, `9>&-` fd closes, atomic report write, and `TERM`/`INT` traps.

2. **blocking** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L30` (`scripts/tests/plugins/grafana_dashboard_bugs.bats:L235`):
   - **Problem:** `{"selected": true, "text": ["All"], "value": ["$__all"]}` is the right Grafana form for this `multi: true, includeAll: true` variable (matching `scripts/etc/argocd/platform-ops/grafana-dashboard-agent-dispatch.yaml:L90-L97` and `scripts/etc/argocd/platform-ops/grafana-dashboard-alertmanager-delivery.yaml:L48-L60`), but the existing test at `grafana_dashboard_bugs.bats:235` asserts `assert manual["current"]["text"] == manual["current"]["value"]`. That assertion fails once `text` is `["All"]` and `value` is `["$__all"]`. The spec forbids loosening existing tests without naming which must change and why (line 84), yet omits line 235.
   - **Fix:** State in Change item 2 and the `Files` row for `grafana_dashboard_bugs.bats` that line 235 must be updated to assert `manual["current"] == {"selected": True, "text": ["All"], "value": ["$__all"]}` because `All` has distinct `text` and `value`.

3. **should fix** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L50` (`scripts/tests/plugins/dev_hub.bats:L22`, `scripts/tests/promtool.bash:L7`):
   - **Problem:** `dev_hub.bats:22` overrides `HOME="${TEST_ROOT}/home"` in `setup()`. `k3dm_promtool` (`promtool.bash:5-14`) checks `$PROMTOOL`, then `$HOME/.local/bin/promtool`, then `PATH`. On hosts where `promtool` lives only at `~/.local/bin/promtool` (not on `PATH`), calling `k3dm_promtool` inside `dev_hub.bats` fails with `promtool not found`.
   - **Fix:** Instruct the worker to resolve and export `PROMTOOL` in `dev_hub.bats`'s `setup_file()` before `setup()` replaces `HOME`, or place the rule test in its own bats file that does not overwrite `HOME`.

4. **should fix** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L70-L72` (`bin/dr-drill-publish:L50`):
   - **Problem:** Three `must_not` lines have testability/red-before-fix gaps:
     - Line 70 ("a result with the same time but other bytes is replaced, or its numbers are sent") is already green at HEAD (`bin/dr-drill-publish:50` rejects any existing stamp, already tested by `dr_drill_publish.bats:68-78`); it is an invariant, not pre-fix red.
     - Line 72 ("a part of the automatic drill ... comes into v1.51.2") is also already green at HEAD; it is a scope guard, not pre-fix red.
     - Line 71 ("the how-to makes a key that the restore refuses on age 1.4") has no test file assigned in the `Files` table (lines 41-54) and does not specify how to test it offline independently of the host's installed `age` version.
   - **Fix:** Label lines 70 and 72 as invariants rather than pre-fix red requirements, and assign line 71 to a test file in the `Files` table (e.g., `scripts/tests/bin/dr_drill.bats`) with an explicit offline check on `docs/howto/hub-dr-drill.md` (asserting `age-keygen -pq=false` and no bare `age-keygen -o`).

5. **should fix** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L19` (`scripts/etc/argocd/platform-ops/prometheusrule.yaml:L22-L23`, `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml:L53`):
   - **Problem:** `federate-acg` (`kube-prometheus-stack-values.yaml:53`) federates `job=~"node-exporter|kubelet|kube-state-metrics|istiod|envoy"` with `cluster="ubuntu-k3s"` into hub Prometheus. `DevHubNearQuota` (`prometheusrule.yaml:22-31`, also labeled `cluster: hub`) queries `container_memory_working_set_bytes` (`kubelet`) and `kube_resourcequota` (`kube-state-metrics`) without `cluster=""`. It avoids misfiring today only because ACG has no `dev-hub` namespace. (`TrivyOperatorScanJobFailures` at `:109` also queries `kube_job_status_failed` without `cluster=""`, though it carries no `cluster: hub` label.)
   - **Fix:** Either add `cluster=""` to both selectors in `DevHubNearQuota`, or record in `Facts` that `DevHubNearQuota` was audited and intentionally left unchanged because `dev-hub` is hub-only.

6. **minor** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L76` (`bin/ldap-bulk-import:L251-L252`, `bin/dr-drill:L37`):
   - **Problem:** Lines 76 and 85 require bash 3.2 and bash 5 to pass, while `bin/ldap-bulk-import:251-252` (`declare -A`) and `bin/dr-drill:37,246` (`declare -A`, `mapfile`) require bash 4+ if invoked via `/bin/bash` directly.
   - **Fix:** Clarify that the `.bats` harness runs under bash 3.2 and bash 5 while `bin/ldap-bulk-import` and `bin/dr-drill` are invoked as executables via `#!/usr/bin/env bash` (as `dr_drill.bats:154` does), not via `bash bin/...`.

7. **minor** — `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md:L31` (`docs/howto/ldap-bulk-user-import.md:L23-L31`, `bin/ldap-bulk-import:L21`):
   - **Problem:** Change item 3 does not specify whether the `-n identity` examples at `docs/howto/ldap-bulk-user-import.md:31,78,144` should also be simplified alongside the stale-default text at `:23-24` and `:160`, and `bin/ldap-bulk-import:21` uses a single-quoted heredoc (`cat << 'EOF'`) where `${LDAP_NAMESPACE:-identity}` prints literally.
   - **Fix:** Name the exact doc lines to update (`:23-24`, `:31`, `:78`, `:144`, `:160`) and confirm the literal help text expected at `bin/ldap-bulk-import:41`.

VERDICT: READY WITH FIXES
