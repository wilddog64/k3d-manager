# Blind spec review brief — v1.49.0 child spec `component-inventory-a-hub-version-drift`

**Status:** REVIEW BRIEF — 2026-12-05 · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "go ahead" (spec review before dispatch; the spec's own intents were approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-component-inventory-a-hub-version-drift.md` (the spec under review); bin/k3dm-orbstack-metrics, scripts/tests/bin/test_orbstack_metrics.py, scripts/tests/fixtures/component-inventory/, scripts/etc/argocd/vars.sh, scripts/plugins/vault.sh, scripts/etc/argocd/applicationsets/eso.yaml, scripts/etc/argocd/applicationsets/observability.yaml, scripts/etc/e2e/keycloak.yaml, scripts/etc/machine/hub-push-forwards.list, scripts/etc/machine/brew.hub.list; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Is every `must_not` red on pre-fix code or on the named mutant, and is each "no effect" item paired with a positive control?
2. Do the committed fixtures (captured on m5, 2026-12-05) actually support every parsing rule and table row the spec states? Name any row or rule the fixtures contradict or do not cover.
3. Are Files and Contract readers complete (grep with file:line)? Will any existing test break that the spec says stays green?
4. Can the worker build this from the spec alone (no parent spec access), with no network or live host? What is ambiguous?
5. Any path to a state change, privileged call, or secret reaching output?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise.
