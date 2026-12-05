# Neon classification brief — 27 untriaged OPEN bugs (triage 2026-12-05)

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind classifier)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "do both as you recommended" (bug triage now; Neon classifies from each doc alone)
**Role:** review — change no files, make no network request; your last message is the classification.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-10-30-host-disk-labels-the-new-hub-as-m4-and-cannot-reach-m2.md` | read only |
| `docs/bugs/2026-10-28-offline-test-all-grep-guard-and-e2e-dispatch-regressions.md` | read only |
| `docs/bugs/2026-11-29-agent-cost-quota-source-tiles-colour-inverted.md` | read only |
| `docs/bugs/2026-11-29-hub-deploy-reports-ok-when-keychain-locked-skips-secret-sync.md` | read only |
| `docs/bugs/2026-11-30-hub-vm-memory-low-fires-on-acg-sandbox-nodes.md` | read only |
| `docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md` | read only |
| `docs/bugs/2026-11-30-wcb-capture-filters-leave-jwt-signature-segment.md` | read only |
| `docs/bugs/2026-11-29-e2e-basket-cart-items-rate-limit-429.md` | read only |
| `docs/bugs/2026-11-30-acg-credentials-signin-clicks-acg-banner-not-form-submit.md` | read only |
| `docs/bugs/2026-11-30-acg-login-submit-fallback-and-mfa-branch-test-gaps.md` | read only |
| `docs/bugs/2026-12-02-argocd-upgrade-make-up-untracked-across-restart.md` | read only |
| `docs/bugs/2026-12-01-webhook-stale-cleanup-confirm-string-truthy.md` | read only |
| `docs/bugs/2026-11-30-hub-promote-record-tag-blocked-by-hub-only-test-failures.md` | read only |
| `docs/bugs/2026-12-01-hub-deploy-diff-quiet-logged-as-git-failure.md` | read only |
| `docs/bugs/2026-12-01-machine-secrets-stream-import-writes-truncated-record.md` | read only |
| `docs/bugs/2026-12-03-cloud-requests-commits-carry-cloud-sandbox-test-identity.md` | read only |
| `docs/bugs/2026-12-02-thread-cleanup-reuses-parent-job-id.md` | read only |
| `docs/bugs/2026-11-30-shopping-cart-deployment-doc-acg-hub-registration-drift.md` | read only |
| `docs/bugs/2026-12-04-hub-dr-key-howto-makes-post-quantum-key-on-age-1-4.md` | read only |
| `docs/bugs/2026-12-04-tw-stock-demo-bars-axis-test-cannot-fail.md` | read only |
| `docs/bugs/2026-12-02-dispatch-land-scope-check-ignores-directory-rows.md` | read only |
| `docs/bugs/2026-12-03-hub-promote-bats-fails-27-under-macos-bash-3-2.md` | read only |
| `docs/bugs/2026-12-04-e2e-runner-replay-publish-back-env-unquoted.md` | read only |
| `docs/bugs/2026-11-29-bugs-dashboard-stale-release-default-blanks-panels.md` | read only |
| `docs/bugs/2026-12-03-waiting-queue-shows-ok-while-ci-running.md` | read only |
| `docs/bugs/2026-12-01-acg-extend-swallows-cdp-error-launches-doomed-second-chrome.md` | read only |
| `docs/bugs/2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model.md` | read only |

## Task

Read **each bug doc alone** (do not open code, other docs, or git history; the doc is the whole input). For each, give:

1. Priority by the repo's rule: P0 outage/data loss/security now; P1 broken without a workaround; P2 degraded with a
   workaround; P3 cosmetic, hygiene or test-only. Ignore the doc's own proposed priority when deciding, then say
   whether you agree with it.
2. One line of reason quoting the doc's evidence.
3. Whether the doc is fixable as written (cause and fix direction clear) or needs investigation first.
4. Any two or more bugs that look like the same root cause or the same file (batch candidates).

## Output

A table: file name (short slug) | your priority | doc's proposed | agree? | fixable / needs investigation | reason.
Then a list of batch groups. No praise, no prose beyond that.
