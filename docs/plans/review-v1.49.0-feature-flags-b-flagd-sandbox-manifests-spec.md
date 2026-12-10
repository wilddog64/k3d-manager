# Blind review brief — v1.49.0 plan 2 child B (flagd on the ACG sandbox)

**Status:** REVIEW BRIEF round 1 — 2026-12-06 (spec rev 1) · reviewer: Neon (blind; medium risk)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-06
**Intent approval words:** "go ahead to start plan 2 and plan 3" (covers writing and blind-reviewing the child specs; the specs' own intents are approved separately)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-feature-flags-b-flagd-sandbox-manifests.md` (the spec under review); scripts/etc/argocd/applicationsets/*.yaml (observability-acg.yaml, services-git.yaml); scripts/etc/argocd/projects/platform.yaml.tmpl; scripts/plugins/argocd.sh (:1177-1200, :1291-1351, :1606-1680); services/shopping-cart-basket/kustomization.yaml; scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml; scripts/tests/plugins/argocd_appset_rollout_stage.bats, appset_envsubst_coverage.bats, argocd_appset_live_overrides.bats, argocd_appproject_orphaned_resources.bats, argocd_vectordb.bats, argocd_tw_stock_demo.bats; scripts/tests/bin/image_pin_drift.bats; bin/cluster-up (:1000-1012); basket k8s/base at ~/src/gitrepo/personal/shopping-carts/shopping-cart-basket (git show origin/main:k8s/base/deployment.yaml); `docs/process/rules.md` (Acceptance block, test controls, contract readers) | read only |

## Questions

1. Will the ApplicationSet, AppProject destination and manifests actually deploy on the sandbox (cluster name ubuntu-k3s, cross-namespace ConfigMap in shopping-cart-apps from a platform-project Application, CreateNamespace off with a Namespace manifest, kustomize namespace on configMapGenerator)?
2. Does any existing suite that globs applicationsets/*.yaml, or reads platform.yaml.tmpl or services/*, break with these files? Name it with file:line.
3. Is the envFrom strategic-merge patch correct against the remote base (container name, no existing envFrom), and is T8's literal-capture approach sound?
4. Are the live-only risks (kube-router netpol vs probes, Istio ambient source identity) correctly framed, and is the Hostinger basket restart gate right?
5. Is every must_not red on its named mutant; any vacuous test?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem, concrete fix. No praise. Do not edit any file.
