# Neon classification brief: priority of 19 open bugs (doc only)

**Status:** review brief, 2026-12-27
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews); classification asked at the grooms of 2026-12-20 and 2026-12-27 ("10 with the P2s (Recommended)": "Neon classifies all 71 now in the background (read only)")
**Intent approved:** operator, 2026-12-27
**Reviewer role:** blind, read-only; read only the bug documents listed below, not their code, not `memory-bank/`, `docs/reviews/` or other bugs

## Task

For each document, from the document alone, give the priority you would set by these words:
P0 outage, data loss or a security hole now; P1 broken without a workaround; P2 degraded with a workaround; P3 cosmetic, hygiene or test-only.
Ignore the priority the document already states until you have decided.

Answer with one line per document, nothing else, in this form:
`<file name> | P<n> | agrees with <stated> or differs from <stated> | <one reason, at most 20 words>`

Never copy a secret, token, password or address out of a document.

## Files

- `docs/bugs/2026-10-02-payment-image-tomcat-critical-cves-bom-lags.md`
- `docs/bugs/2026-12-20-roadmap-push-runs-the-whole-sshd-test-file.md`
- `docs/bugs/2026-12-21-bug-waiting-on-line-goes-stale-after-groom-and-runs.md`
- `docs/bugs/2026-12-21-in-pod-scripts-put-secrets-in-argv.md`
- `docs/bugs/2026-12-21-webhook-down-five-hours-overnight.md`
- `docs/bugs/2026-12-22-land-gate-counts-skipped-bats-tests-as-passed.md`
- `docs/bugs/2026-12-22-redaction-can-break-json-around-a-token.md`
- `docs/bugs/2026-12-23-claude-opus-4-8-has-no-price.md`
- `docs/bugs/2026-12-23-dependabot-automerge-startup-failure-all-cart-repos.md`
- `docs/bugs/2026-12-23-more-mac-scripts-put-secrets-in-argv.md`
- `docs/bugs/2026-12-23-papercut-pull-test-stops-its-helper-too-early.md`
- `docs/bugs/2026-12-23-vcluster-host-context-is-checked-but-not-used.md`
- `docs/bugs/2026-12-24-cloud-and-cluster-credentials-are-plain-files.md`
- `docs/bugs/2026-12-24-dispatch-tests-wait-a-fixed-time.md`
- `docs/bugs/2026-12-24-orbstack-alert-names-the-unguarded-update.md`
- `docs/bugs/2026-12-24-trex-key-waits-when-the-size-changes.md`
- `docs/bugs/2026-12-24-worker-shell-guard-and-lock-path.md`
- `docs/bugs/2026-12-25-board-line-and-waiter-are-gone-after-clear.md`
- `docs/bugs/2026-12-25-webhook-help-starts-a-live-server.md`
