# Blind review: spec for urgent alerts, v1.52.1, Neon, 2026-12-29

**Verdict:** READY WITH FIXES · **Judged by Claude, same day:** all seven findings are true and are in rev 2; question 1: hub only; question 2: Vault only.

---

### Machine & Scope Verification
- Mode: blind, read-only spec review of [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md`)
- Working tree: clean (`git status --short` empty; no files changed)

---

### Findings

#### 1. Existing `alertmanager_config_secret.bats` breaks if left unchanged (Blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L46`) vs [scripts/tests/plugins/alertmanager_config_secret.bats](`scripts/tests/plugins/alertmanager_config_secret.bats#L50-L146`)
- **What goes wrong:** The Contract readers table says `alertmanager_config_secret.bats` will "stay as they are; new tests beside them". That is false for two reasons:
  1. Inserting `delivery = urgent` at `.route.routes[1]` (after Trivy at `[0]`) shifts all later route indices by `+1`, breaking four tests that hard-code indices: line 50 (`.route.routes[2].receiver == "sms-critical"`), lines 58–73 (`.route.routes[1]` ACG and `.route.routes[2]` `sms-critical`), lines 119–125 (`.route.routes[3]` `KubeJobFailed`), and line 144 (`.route.routes[2]` + `.route.routes[3]`).
  2. Lines 81–86 and 107–111 render `alertmanager.yaml.tmpl` with bare `envsubst < "${tmpl}"` (only the three SMTP vars set, marker block not stripped). `ALERTMANAGER_SLACK_URL` expands to `''`, leaving `api_url: ''` in `slack_configs`, which `amtool config routes test` rejects.
- **Example:** In [alertmanager_config_secret.bats](`scripts/tests/plugins/alertmanager_config_secret.bats#L58-L60`), `yq -r '.route.routes[1].receiver'` expects `platform-warning`, but with `delivery = urgent` inserted after Trivy it returns `urgent`.

#### 2. Existing `test_alertmanager_notify_behaviour.py` (and `test_kine_compaction_stalled.py`) break if left unchanged (Blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L46`) vs [scripts/tests/observability/test_alertmanager_notify_behaviour.py](`scripts/tests/observability/test_alertmanager_notify_behaviour.py#L78-L120`) and [scripts/tests/observability/test_kine_compaction_stalled.py](`scripts/tests/observability/test_kine_compaction_stalled.py#L36`)
- **What goes wrong:** The spec claims `test_alertmanager_notify_behaviour.py` can stay as it is. In reality, `render_template()` (lines 78–89) only substitutes `${ALERTMANAGER_GMAIL_FROM}`, `${ALERTMANAGER_GMAIL_APP_PW}`, and `${ALERTMANAGER_SMS_GATEWAY}` without stripping the Slack marker block, and `rewrite_for_test()` (lines 107–116) only rewrites `email_configs` to `webhook_configs` and leaves `slack_configs` untouched.
- **Example:** `test-config.yaml` written at line 135 retains `slack_configs: [{api_url: '${ALERTMANAGER_SLACK_URL}', ...}]`. Alertmanager v0.27.0 fails config validation at container startup, failing all 6 container tests in `test_alertmanager_notify_behaviour.py` and `test_notification_reaches_platform_warning_only` in `test_kine_compaction_stalled.py` (which imports and yields from `notify.alertmanager` at line 36).

#### 3. False statement about `set -x` trace protection in `_observability_apply_alertmanager_config` (Blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L35`) vs [scripts/plugins/observability.sh](`scripts/plugins/observability.sh#L163-L212`)
- **What goes wrong:** Fix 4 says the Slack URL is kept out of `set -x` traces "as with the password of the mail today". That is false: `_observability_apply_alertmanager_config` has **no** `set +x` / `_no_trace` guard (unlike `observability_apply_private_overlay` at [observability.sh:97-103](`scripts/plugins/observability.sh#L97-L103`) and `_observability_seed_grafana_if_absent` at [observability.sh:227-240](`scripts/plugins/observability.sh#L227-L240`)).
- **Example:** Calling `_observability_apply_alertmanager_config` with `set -x` traces `_vault_token=...` (line 168), `printf 'X-Vault-Token: %s\n' ...` (line 173), `_gmail_app_pw=...` (line 190), `ALERTMANAGER_GMAIL_APP_PW=...` (line 196), and `printf '%s' "${_am_config}"` (line 202, printing the whole rendered YAML) directly to stderr. Fix 4 must require wrapping `_observability_apply_alertmanager_config` (or its secret-handling body) in `case $- in *x*) _wasx=1; set +x ;; esac` + restore.

#### 4. Missing `## Files` section and missing callers/readers in Contract readers (Blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L38-L48`) and [line 87](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L87`)
- **What goes wrong:** The spec has no `## Files` table listing the exact editable files, yet Rules says "If another file is needed, stop and say which", and Fix 7 says only "`docs/guides/` (the guide of the alerts)" when both [docs/guides/alerting.md](`docs/guides/alerting.md`) and [docs/guides/alert-delivery.md](`docs/guides/alert-delivery.md`) exist. Several callers/readers found by grep are also missing from Contract readers:
  - [scripts/tests/observability/test_kine_compaction_stalled.py](`scripts/tests/observability/test_kine_compaction_stalled.py#L21-L36`) (reuses `test_alertmanager_notify_behaviour.py` fixture).
  - [scripts/tests/lib/observability.bats](`scripts/tests/lib/observability.bats#L57`) (also lines 158, 247): its `curl` stub uses `*"/v1/secret/data/k3d-manager/alertmanager"*)`, whose trailing `*` also matches `/v1/secret/data/k3d-manager/alertmanager-slack` and returns SMTP JSON without `url`.
  - [scripts/tests/plugins/e2e_observability.bats](`scripts/tests/plugins/e2e_observability.bats#L13`) (lines 455, 462–463 read `alertmanager.yaml.tmpl` with `yq`).
  - [Makefile](`Makefile#L1452`) (`restore-google-app-password` also writes `k3d-manager/alertmanager` as a whole) and [Makefile:245](`Makefile#L245`) (`.PHONY`).
  - [scripts/etc/argocd/platform-ops/grafana-dashboard-alertmanager-delivery.yaml](`scripts/etc/argocd/platform-ops/grafana-dashboard-alertmanager-delivery.yaml#L198`) (panel description documents the routing rules).
- **Example:** In [scripts/tests/lib/observability.bats:57](`scripts/tests/lib/observability.bats#L57`), `case "$*" in *"/v1/secret/data/k3d-manager/alertmanager"*)` matches `http://127.0.0.1:18200/v1/secret/data/k3d-manager/alertmanager-slack` and serves `{"data":{"data":{"gmail_from":...}}}` instead of a 404 or Slack secret.

#### 5. Test gaps allow wrong builds to pass `must 1`, `must_not 1`, `must_not 2`, and `must_not 3` (Blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L52-L69`)
- **What goes wrong & wrong builds that pass all listed tests:**
  1. **Timer assertions missing (`must 1` & `must_not 2`):** Test 3 uses `amtool config routes test`, which only outputs the receiver name (`sms-critical` / `urgent`), not `group_wait` (see [alertmanager_config_secret.bats:87-96](`scripts/tests/plugins/alertmanager_config_secret.bats#L87-L96`)). Meanwhile [test_alertmanager_notify_behaviour.py:101-106](`scripts/tests/observability/test_alertmanager_notify_behaviour.py#L101-L106`) rewrites every `group_wait` to `1s`. **Wrong build:** omit `group_wait: 30s` from the `urgent` route, or change root `group_wait: 5m` to `30s` — all tests in `## Tests` still pass. Fix: explicitly assert in YAML/yq that root `group_wait == "5m"`, `sms-critical` has no `group_wait` override, and `urgent` has `group_wait == "30s"`, `group_interval == "5m"`, `repeat_interval == "4h"`.
  2. **Combined quote + newline test lets `grep -qE` line-by-line bypass pass (`must_not 1`):** Test 4 lists "a quote and a line break inside" as one case and does not test bare `https://hooks.slack.com/services/`. **Wrong build:** copy `Makefile:1412-1417`'s `printf '%s' "$url" | grep -qE '^https://hooks\.slack\.com/services/[A-Za-z0-9/_-]*$'`. If the test puts `"` on line 1, `grep` rejects line 1 and passes Test 4, yet still accepts `https://hooks.slack.com/services/T1/B2/x\ninjected: true` (line 1 matches!) and bare `https://hooks.slack.com/services/`. Fix: test quote, bare prefix, and valid-prefix-plus-newline (`.../T1/B2/x\nbad: 1`) as **separate** cases, and validate whole-string (e.g. Python `re.fullmatch(r'https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+', s)` or bash `[[ "$url" =~ ^https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+$ ]]` with newline check).
  3. **Leakage checks omit `python3`/`sed`/`awk` argv and `make alertmanager-slack-secret` (`must_not 3`):** Test 5 only checks output, trace, and stubbed `kubectl`/`curl` in `_observability_apply_alertmanager_config`. **Wrong build:** pass `"${_slack_url}"` as a positional CLI argument to `python3 -c` or `sed` in `observability.sh`, or echo/pass `$$_url` in argv in `make alertmanager-slack-secret` — Tests 5 and 6 still pass. Fix: include `make alertmanager-slack-secret` in the no-leak test and forbid passing the URL in any subprocess argv (env/stdin only).

#### 6. Marker line syntax not specified as YAML comments (Non-blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L33`)
- **What goes wrong:** Fix 2 says "The Slack block stands between two marker lines" without specifying YAML comments (`# ...`).
- **Example:** [dr_alert_rules.bats:19](`scripts/tests/plugins/dr_alert_rules.bats#L19`), [test_alert_delivery_rule.py:113](`scripts/tests/bin/test_alert_delivery_rule.py#L113`), and [e2e_observability.bats:455](`scripts/tests/plugins/e2e_observability.bats#L455`) parse the raw `alertmanager.yaml.tmpl` with `yaml.safe_load` / `yq`. Non-comment markers break all three.

#### 7. Non-TTY stdin handling in `make alertmanager-slack-secret` vs Test 6 (Non-blocking)
- **Where:** [docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L36`) & [L58](`docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md#L58`) vs [Makefile:1399-1402](`Makefile#L1399-L1402`)
- **What goes wrong:** `alertmanager-secret` wraps `read` in `if [ -t 0 ]`. If `alertmanager-slack-secret` copies that guard without an env/non-TTY read path, piping wrong input in Test 6 (`printf 'http://bad\n' | make alertmanager-slack-secret`) skips `read` and exits via the empty-input branch without ever testing the URL format check (verified in bash: `read -r -s` works on a pipe without `[ -t 0 ]`, returning `rc=0`).

---

### Answers to Review Questions 2 (route order & fan-out) and 5 (scope)
- **Route order & `alertmanager-config.yaml`:** With `alertmanagerConfigMatcherStrategy: type: None` ([kube-prometheus-stack-values.yaml:133-134](`scripts/etc/helm/observability/kube-prometheus-stack-values.yaml#L133-L134`)), Prometheus Operator prepends [alertmanager-config.yaml](`scripts/etc/argocd/platform-ops/alertmanager-config.yaml#L9-L14`) (`k3dm-analyze`, matching only 5 ArgoCD/Trivy alertnames) with `continue: true`. An urgent alert does not match `k3dm-analyze`, falls through Trivy (`routes[0]`), matches `delivery = urgent` (`routes[1]`, no `continue: true`), and stops before `platform-warning` (ACG) and `sms-critical` — so it goes once, to `urgent` (SMS + Slack).
- **One way holding up the other:** Alertmanager v0.27.0's `FanoutStage` runs `email_configs` and `slack_configs` in parallel goroutines, so a 500 or unresponsive Slack sink does not block SMS and a down SMTP server does not block Slack.
- **Scope (Q5):** Nothing in `## Fix` is bigger than the bug needs.

---

### Questions
1. **ACG/Hostinger propagation:** `_observability_apply_alertmanager_config` is called for both the hub ([observability.sh:56](`scripts/plugins/observability.sh#L56`)) and ACG/Hostinger ([observability.sh:799](`scripts/plugins/observability.sh#L799`)). Is it intentional that the private Slack incoming webhook URL is also written into `monitoring/alertmanager-smtp-secret` on the ACG/Hostinger cluster?
2. **Keychain backup:** `make alertmanager-secret` backs up SMTP credentials to macOS Keychain ([Makefile:1421-1426](`Makefile#L1421-L1426`), listed in [scripts/etc/machine/secrets.hub.list:13-15](`scripts/etc/machine/secrets.hub.list#L13-L15`)). Should `make alertmanager-slack-secret` remain Vault-only (no Keychain backup), or also back up to Keychain?

---

### Files Changed
- None (read-only review).

VERDICT: READY WITH FIXES
