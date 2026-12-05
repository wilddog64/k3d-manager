# Blind spec review brief — v1.49.0 plan 5 `platform-component-inventory-lifecycle-intelligence`

**Status:** REVIEW BRIEF — 2026-12-05 · reviewers: Neon and Fable (blind, independent; medium risk: read-only inventory)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "so can we have fable/neon review 4, and 5 specs then send me intents?" (review only; the spec's evidence intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-platform-component-inventory-lifecycle-intelligence.md` (the spec under review); `docs/plans/v1.49.0-host-control-plane-lifecycle-management.md`; `docs/howto/app-cve-scan-auth.md`; `docs/howto/hub-argocd-upgrade.md`; `docs/howto/m5-hub-migration.md`; `scripts/etc/grafana/`, `scripts/etc/observability/`, `scripts/etc/prometheus/` (existing dashboards and metrics conventions); the CVE promoter and Trivy tooling under `bin/` and `scripts/` (find them); `docs/bugs/2026-12-02-cve-promoter-cosign-gate-off-in-deployed-cronjob.md`; `docs/process/rules.md` (Acceptance block, contract readers, test controls, security rules on pins) | read only |

## Questions

1. Currency: the spec was written 2026-10-26. Does it still match the repo (hosts m4/m5 roles, existing CVE/Trivy,
   image attestation, pin-review and metrics tooling)? List every statement that is now stale.
2. Dispatchability: is it dispatchable as written under `docs/process/rules.md` — exact Files table, Contract readers,
   evidence `intent` lines, every `must_not` red on pre-fix code, runnable offline gate? What is missing?
3. Scope: D1–D5 and Phases A–C — one plan or several? Propose the smallest Phase A slice that is useful alone and
   say what it must not include.
4. Truthfulness: can any record report a running version, `current` or `secure` without a measurement? Are the
   metric cardinality and redaction rules concrete enough to test?
5. Overlap: what duplicates existing tooling (CVE scan/promoter, Dependabot, pin-review rule) or plan 4?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
