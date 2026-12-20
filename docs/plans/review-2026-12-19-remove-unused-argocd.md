# Blind review brief — remove the unused ArgoCD from app clusters (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intent goes to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## Questions

1. Can any path delete more than the unused ArgoCD, or delete it without the checks of the live order? Is the reason for keeping the labels in step 1 right?
2. After step 1, does anything in the repo still create or need `platform-helm`, the sandbox namespace `cicd` or the Secret `argocd-redis`?
3. Is the live order complete and safe? What happens if a sandbox registration is stale while the ApplicationSet is deleted?
4. Is each test red on its mutant or on the current code? Which existing test breaks and is not listed?
5. Missing files or readers?

## Files

- `docs/bugs/2026-12-19-hostinger-runs-an-unused-end-of-life-argocd.md` (read only)
- `scripts/etc/argocd/applicationsets/platform-helm.yaml` (read only)
- `scripts/plugins/argocd.sh` (read only)
- `scripts/lib/providers/k3s-hostinger.sh` (read only)
- `bin/cluster-preflight` (read only)
- `bin/cluster-up` (read only)
- `scripts/tests/lib/provider_contract.bats` (read only)
- `scripts/tests/bin/cluster_preflight_pin_guard.bats` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
