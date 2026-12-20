# Neon classification brief: priority of 71 open bugs (doc only)

**Status:** review brief, 2026-12-20
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); classification asked at the groom of 2026-12-20 ("10 with the P2s (Recommended)": "Neon classifies all 71 now in the background (read only)")
**Intent approved:** operator, 2026-12-20
**Reviewer role:** blind, read-only; read only the bug documents listed below, not their code, not `memory-bank/`, `docs/reviews/` or other bugs

## Task

For each document, from the document alone, give the priority you would set by these words:
P0 outage, data loss or a security hole now; P1 broken without a workaround; P2 degraded with a workaround; P3 cosmetic, hygiene or test-only.
Ignore the priority the document already states until you have decided.

Answer with one line per document, nothing else, in this form:
`<file name> | P<n> | agrees with <stated> or differs from <stated> | <one reason, at most 20 words>`

Never copy a secret, token, password or address out of a document.

## Files

- `docs/bugs/2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit.md`
- `docs/bugs/2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps.md`
- `docs/bugs/2026-11-30-hub-vm-memory-low-fires-on-acg-sandbox-nodes.md`
- `docs/bugs/2026-11-30-wcb-capture-filters-leave-jwt-signature-segment.md`
- `docs/bugs/2026-12-02-argocd-upgrade-make-up-untracked-across-restart.md`
- `docs/bugs/2026-12-02-dispatch-land-scope-check-ignores-directory-rows.md`
- `docs/bugs/2026-12-02-thread-cleanup-reuses-parent-job-id.md`
- `docs/bugs/2026-12-03-cloud-requests-commits-carry-cloud-sandbox-test-identity.md`
- `docs/bugs/2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2.md`
- `docs/bugs/2026-12-03-waiting-queue-shows-ok-while-ci-running.md`
- `docs/bugs/2026-12-04-e2e-runner-replay-publish-back-env-unquoted.md`
- `docs/bugs/2026-12-07-codex-ask-commands-not-audited.md`
- `docs/bugs/2026-12-07-codex-ask-login-copy-can-outlive-ask.md`
- `docs/bugs/2026-12-07-codex-dispatch-project-p2-p4-fail-under-bash32.md`
- `docs/bugs/2026-12-07-webhook-analyze-routing-oversize-body-econnreset-under-load.md`
- `docs/bugs/2026-12-08-ask-audit-tests-a3-a4-two-weak-assertions.md`
- `docs/bugs/2026-12-08-ask-claude-prompt-lists-tools-the-sandbox-denies.md`
- `docs/bugs/2026-12-08-ask-filing-git-fails-gitconfig-symlink-denied-by-sandbox.md`
- `docs/bugs/2026-12-08-deploy-argocd-ignores-its-flags-placeholder-parser.md`
- `docs/bugs/2026-12-08-dr-drill-alerts-silent-when-pushgateway-loses-series.md`
- `docs/bugs/2026-12-08-dr-drill-publish-cannot-retry-metrics-push-after-commit.md`
- `docs/bugs/2026-12-08-hostname-drift-to-mac-breaks-host-identity-checks.md`
- `docs/bugs/2026-12-08-ldap-bulk-import-defaults-to-directory-namespace.md`
- `docs/bugs/2026-12-09-ask-commands-log-records-filter-decision-not-sandbox-outcome.md`
- `docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md`
- `docs/bugs/2026-12-10-ask-bash-scope-check-bypassed-by-backslash-brace-and-split-dot-paths.md`
- `docs/bugs/2026-12-10-hostinger-monitoring-and-nodeports-open-on-public-ipv4.md`
- `docs/bugs/2026-12-10-hub-grafana-metrics-public-unauthenticated.md`
- `docs/bugs/2026-12-10-hub-no-off-host-liveness-or-power-alert.md`
- `docs/bugs/2026-12-10-trex-refresh-time-shown-as-raw-epoch.md`
- `docs/bugs/2026-12-10-tw-stock-demo-readme-grafana-grant-excludes-tagged-operator-devices.md`
- `docs/bugs/2026-12-11-codex-dispatch-ledger-resume-argv-count-races-under-load.md`
- `docs/bugs/2026-12-11-shopping-cart-deployed-images-carry-fixable-cves.md`
- `docs/bugs/2026-12-12-agent-sessions-inherit-shell-credentials.md`
- `docs/bugs/2026-12-12-dispatch-files-table-bare-names-land-out-of-scope.md`
- `docs/bugs/2026-12-12-hermes-reachability-copies-unchecked-host-values.md`
- `docs/bugs/2026-12-12-hermes-text-messages-not-set-up-on-hub.md`
- `docs/bugs/2026-12-12-hermes-withdraws-repair-and-says-resolved-while-fault-remains.md`
- `docs/bugs/2026-12-12-hostinger-k3sup-install-unpinned-k3s-version.md`
- `docs/bugs/2026-12-12-make-up-dry-run-still-reconciles-the-hub.md`
- `docs/bugs/2026-12-12-webhook-redact-misses-tokens-joined-to-text.md`
- `docs/bugs/2026-12-13-acg-watch-retries-extend-forever-after-sandbox-expired.md`
- `docs/bugs/2026-12-13-cluster-status-hides-user-names-as-secrets.md`
- `docs/bugs/2026-12-13-dispatch-land-tests-can-reach-a-real-cluster.md`
- `docs/bugs/2026-12-13-dispatch-without-model-uses-codex-default-not-luna.md`
- `docs/bugs/2026-12-13-e2e-results-refused-by-hub-after-home-network-change.md`
- `docs/bugs/2026-12-13-keycloak-admin-login-in-curl-argv.md`
- `docs/bugs/2026-12-13-promote-waiting-alert-reads-as-release-ready.md`
- `docs/bugs/2026-12-13-slack-cluster-job-failure-posts-make-output-and-traceback.md`
- `docs/bugs/2026-12-13-vault-seed-puts-secret-values-in-argv.md`
- `docs/bugs/2026-12-14-alert-analysis-shows-literal-double-asterisks-in-slack.md`
- `docs/bugs/2026-12-14-dispatch-prune-keeps-everything-after-release-branch-cleanup.md`
- `docs/bugs/2026-12-15-promote-authority-bats-stub-fails-under-macos-bash-3-2.md`
- `docs/bugs/2026-12-15-retro-embeddings-carry-almost-no-topic-text.md`
- `docs/bugs/2026-12-15-tailscale-policy-file-missing-live-tag-kgi-rules.md`
- `docs/bugs/2026-12-15-webhook-make-target-and-posix-capture-timeouts-wait-unbounded.md`
- `docs/bugs/2026-12-17-ask-failure-posts-raw-cli-log-and-prompt-to-slack.md`
- `docs/bugs/2026-12-17-codex-0178-luna-runs-stop-after-few-commands.md`
- `docs/bugs/2026-12-17-nightly-offline-suite-red-33-days-five-bats-tests.md`
- `docs/bugs/2026-12-17-tw-stock-make-demo-host-install-host-var-shell-injection.md`
- `docs/bugs/2026-12-18-ask-docs-count-answer-drops-high-priority-and-says-sources-none.md`
- `docs/bugs/2026-12-18-tw-stock-live-kline-price-label-covers-last-candle.md`
- `docs/bugs/2026-12-18-wcb-capture-c8-sitting-openssh-10-6-readback-and-stale-run-signals.md`
- `docs/bugs/2026-12-18-wcb-capture-c9-drops-outcomes-and-leaves-sshd-up.md`
- `docs/bugs/2026-12-19-argocd-servicemonitors-get-a-second-owner-after-each-upgrade.md`
- `docs/bugs/2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md`
- `docs/bugs/2026-12-19-hub-deploy-targets-read-shared-fetch-head.md`
- `docs/bugs/2026-12-20-cluster-up-and-refresh-drop-dns-names-after-a-failed-read.md`
- `docs/bugs/2026-12-20-hermes-watches-nothing-while-it-refreshes-the-search-index.md`
- `docs/bugs/2026-12-20-hub-host-name-repair-failure-does-not-stop-the-hostinger-refresh.md`
- `docs/bugs/2026-12-20-trex-source-timeout-needs-the-kill-program.md`
