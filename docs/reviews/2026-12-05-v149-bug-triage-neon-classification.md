# Neon classification — 27 untriaged OPEN bugs (2026-12-05)

Slug `v149-bug-triage-neon` (agy, gemini-4-neon-medium), brief `docs/plans/review-v1.49.0-bug-triage-classify.md`; each doc read alone.

| File (short slug) | Your priority | Doc's proposed | Agree? | Fixable / needs investigation | Reason |
|---|---|---|---|---|---|
| `2026-10-30-host-disk-labels-the-new-hub-as-m4-and-cannot-reach-m2` | P2 | P2 | yes | fixable (already LIVE-VERIFIED) | Original bug mislabelled M5 disk as `m4` and left `m2` down with `K3DM_DISK_TARGETS`/manual ssh workaround; header is already `LIVE-VERIFIED 2026-11-11` (`1708c97a`/`cf86a93f`), only stale mid-doc `**Status:** OPEN` at `:126` remains. |
| `2026-10-28-offline-test-all-grep-guard-and-e2e-dispatch-regressions` | P3 | P2 | no | fixable (already LIVE-VERIFIED) | Offline test-gate/fixture failures plus one `bin/k3dm-orbstack-upgrade:168` `curl \| grep -q` hazard ("no established production or Hostinger outage"); header is already `LIVE-VERIFIED` (`6578fb95`/`418ea8aa`, 4312 cases 0 failed), only stale mid-doc `**Status:** OPEN` at `:280` remains. |
| `2026-11-29-agent-cost-quota-source-tiles-colour-inverted` | P3 | P3 | yes | fixable | Cosmetic only: panels 134–136 in `grafana-dashboard-agent-cost.yaml` show "fresh" in red and "no source" in green due to default `[{green, null}, {red, 1}]` thresholds, while "The values are correct". |
| `2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync` | P2 | P2 (Claude P3 / Fable P2) | yes | fixable | `bin/k3dm-hub-deploy` exits 0 with `platform-ops ok` after `argocd.sh:1824` skips syncing 4 Secrets on a locked Keychain ("A rotated value would have stayed stale on the hub"); workaround: unlock and rerun `make platform-ops`. |
| `2026-11-30-hub-vm-memory-low-fires-on-acg-sandbox-nodes` | P2 | P3 | no | fixable | `prometheusrule.yaml:13` lacks `cluster=""`, causing recurring false `HubVmMemoryLow` (`cluster: hub`) alerts whenever a 3.75 GiB ACG sandbox node is up while hub nodes have 11.3–11.8 GiB free; workaround: check `cluster` label manually. |
| `2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob` | P2 | P2 | yes | needs investigation | `app-cve-scan-cronjob.yaml:106-107` sets `COSIGN_VERIFY: "0"` and omits `COSIGN_VERIFY_ATTESTATION`, disabling the promoter signature gate (mitigated by Kyverno admission, live mode not re-read); needs dry run against current candidates and decision to enable or leave off. |
| `2026-11-30-wcb-capture-filters-leave-jwt-signature-segment` | P3 | P3 | yes | fixable | Defence-in-depth hygiene: `filters.py:47,83` and `scan.py:14` leave `.<signature>` behind, but "no code path writes a JWT to an artifact today; the c8 child d spec scrubs full JWTs itself". |
| `2026-11-29-e2e-basket-cart-items-rate-limit-429` | P3 | P2 (Claude P2 / Fable P3) | no | needs investigation | Test-only: e2e run `1796009699-15077` had 2 flaky tests on basket HTTP 429s that passed on Playwright retry (0 failed), no production impact; needs confirming basket's `RATE_LIMIT` env var names at deployed tag. |
| `2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit` | P2 | P2 | yes | fixable | `sandbox.js:140` page-wide submit selector matches the ACG banner on Pluralsight's new page and `isVisible({ timeout })` ignores timeout, breaking unattended `make creds`; workaround: manual sign-in in automation Chrome then rerun. |
| `2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps` | P3 | P3 | yes | fixable | Test-only gaps in `pluralsight_login.test.js` plus a `type="button"` form edge case not present on live Pluralsight pages ("both live submits are `type="submit"`"). |
| `2026-12-02-argocd-upgrade-make-up-untracked-across-restart` | P2 | P3 | no | fixable | `scripts/lib/webhook/lifecycle.py:263-266` spawns `make up` (`setsid=True`) without recording pid or `<job>/action`, so a webhook restart marks it `lost` while `make up` keeps running and a second cluster `up` can overlap it. |
| `2026-12-01-webhook-stale-cleanup-confirm-string-truthy` | P3 | P3 | yes | fixable | Latent input-validation hygiene at `bin/k3dm-webhook:2891` (`bool("false") == True`); "the path is not reached by today's callers" because Slack relay sends a real JSON boolean. |
| `2026-11-30-hub-promote-record-tag-blocked-by-hub-only-test-failures` | P2 | P2 | yes | needs investigation | Pre-push tag hook failed twice on hub-only test failures (`makefile_install_pytest_venv.bats` `Y-N3` and `provider_contract.bats`), stopping `hub-deploy` before reconcile and dropping rollback tags; workaround: rerun `hub-deploy`; `provider_contract.bats` hub failure not yet captured. |
| `2026-12-01-hub-deploy-diff-quiet-logged-as-git-failure` | P3 | P3 | yes | fixable | Cosmetic log noise: `bin/k3dm-hub-deploy:200,315` prints `git command failed (1)` on expected `git diff --quiet` exit 1; deploy succeeds and real git errors (>1) still stop the deploy. |
| `2026-12-01-machine-secrets-stream-import-writes-truncated-record` | P2 | P2 (Claude P3 / Fable P2) | yes | fixable | Integrity defect in `bin/k3dm-machine-secrets:98-103,183-194`: a mid-record ssh drop ending at an even hex length writes a truncated secret to Keychain before `result=$?` is checked; workaround: rerun `pull`. |
| `2026-12-03-cloud-requests-commits-carry-cloud-sandbox-test-identity` | P3 | P3 | yes | fixable | Hygiene/cosmetic: 32 commits on `origin/cloud-requests` carry `t <t@t>` from `bin/k3dm-cloud-request:65-93`; "Harmless data, but a placeholder identity in public history". |
| `2026-12-02-thread-cleanup-reuses-parent-job-id` | P2 | P3 | no | fixable | `bin/k3dm-webhook` runs `cleanup-stale-sandbox` under the parent `job_id`, overwriting/conflating the parent thread anchor's status, output, and ledger events so readers cannot tell them apart. |
| `2026-11-30-shopping-cart-deployment-doc-acg-hub-registration-drift` | P3 | P3 | yes | fixable | Documentation-only drift in `docs/architecture/shopping-cart-deployment.md:250,256` ("Impact: documentation only"), contradicting `e2e.sh` and `k3s-aws.sh:304`. |
| `2026-12-04-hub-dr-key-howto-makes-post-quantum-key-on-age-1-4` | P2 | P2 (Claude P3 / Neon P2) | yes | fixable | `docs/howto/hub-dr-drill.md:38` produces `AGE-SECRET-KEY-PQ-1` on age 1.4+, which `bin/dr-drill:191` and `hub_data.sh:1207-1208` refuse; current key works and `age-keygen -pq=false` is the workaround. |
| `2026-12-04-tw-stock-demo-bars-axis-test-cannot-fail` | P3 | P3 | yes | fixable | Test-only coverage gap (`test_bars_axis_steps_and_unchanged_output` passes with row-0/col-0 `dataMax` mutant) plus 4 low/extreme-value nits; "The live code is correct". |
| `2026-12-02-dispatch-land-scope-check-ignores-directory-rows` | P2 | P3 | no | fixable | `bin/k3dm-codex-dispatch:875-885` rejects files under trailing-`/` Files-table directory rows (hit 3 times: plans 1, 3, 4), forcing `--allow-out-of-scope`, which disables the scope guard for the entire land. |
| `2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2` | P3 | P3 | yes | needs investigation | Test-only: `scripts/tests/bin/hub_promote.bats` fails 27/78 under macOS `/bin/bash` 3.2.57 (78/78 under bash 5.3; CI and hub run bash 5); exact bash-4+ construct not yet identified. |
| `2026-12-04-e2e-runner-replay-publish-back-env-unquoted` | P3 | P3 | yes | fixable | Quoting hygiene (A03) in `scripts/plugins/e2e_remote.sh:948-961`: `E2E_M2_PUBLISH_BACK_HOST`, `E2E_M2_PUBLISH_BACK_KEY`, and `E2E_M2_REMOTE_REPORT_DIR` are unquoted in the ssh command; values come from operator's local config. |
| `2026-11-29-bugs-dashboard-stale-release-default-blanks-panels` | P2 | P2 | yes | fixable | `grafana-dashboard-bugs.yaml` saves `current: ["v1.43.6"]`, blanking 21 panels on load even in Auto mode once `v1.43.6` ages out; workaround: select "All" in Manual releases. |
| `2026-12-03-waiting-queue-shows-ok-while-ci-running` | P3 | P3 | yes | fixable | Cosmetic display in `scripts/lib/waiting_queue.py:84-85`: prints `ci: - ok` while checks are `queued`/`in_progress`; running CI does not require operator action. |
| `2026-12-01-acg-extend-swallows-cdp-error-launches-doomed-second-chrome` | P2 | P2 | yes | needs investigation | `acg_extend.js:187-197` discards CDP connect errors and launches a doomed second Chrome on the locked profile (and standalone fallback fails on bot-check interstitial), failing `make e2e-sandbox-provision`; workaround: relaunch Chrome via `acg_get_credentials`; CDP failure cause and 102-tab leak unknown. |
| `2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model` | P2 | P2 | yes | fixable | `scripts/lib/webhook/agent.py:36` defaults to withdrawn `gemini-3.8-flash-medium`, breaking the agy AI analysis candidate unless `K3DM_ANALYSIS_MODEL` is set or another candidate handles it. |

### Batch groups

1. **Already `LIVE-VERIFIED` docs with stale mid-doc `**Status:** OPEN` lines (triage cleanup):**
   - `2026-10-30-host-disk-labels-the-new-hub-as-m4-and-cannot-reach-m2` (`:126`)
   - `2026-10-28-offline-test-all-grep-guard-and-e2e-dispatch-regressions` (`:280`)
2. **Upstream `lib-foundation` ACG Playwright (`scripts/lib/acg/playwright/`):**
   - `2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit` (`lib/sandbox.js`)
   - `2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps` (`lib/pluralsight_login.js` + test)
   - `2026-12-01-acg-extend-swallows-cdp-error-launches-doomed-second-chrome` (`acg_extend.js`)
3. **Webhook stale-sandbox cleanup (`bin/k3dm-webhook`) & webhook runtime (`scripts/lib/webhook/`):**
   - `2026-12-01-webhook-stale-cleanup-confirm-string-truthy` (`bin/k3dm-webhook:2891`)
   - `2026-12-02-thread-cleanup-reuses-parent-job-id` (`bin/k3dm-webhook`)
   - `2026-12-02-argocd-upgrade-make-up-untracked-across-restart` (`scripts/lib/webhook/lifecycle.py:263-266`)
   - `2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model` (`scripts/lib/webhook/agent.py:36`)
4. **Hub deploy (`bin/k3dm-hub-deploy`):**
   - `2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync` (`bin/k3dm-hub-deploy:400`)
   - `2026-12-01-hub-deploy-diff-quiet-logged-as-git-failure` (`bin/k3dm-hub-deploy:200,315`)
5. **Hub promote tests (`hub-promote`):**
   - `2026-11-30-hub-promote-record-tag-blocked-by-hub-only-test-failures`
   - `2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2`
6. **Hub Grafana dashboards (`scripts/etc/argocd/platform-ops/grafana-dashboard-*.yaml`):**
   - `2026-11-29-agent-cost-quota-source-tiles-colour-inverted` (`grafana-dashboard-agent-cost.yaml`)
   - `2026-11-29-bugs-dashboard-stale-release-default-blanks-panels` (`grafana-dashboard-bugs.yaml`)
