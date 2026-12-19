# Blind review brief — Argo CD security patch by image tag (rev 1)

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read other reviewers' output or `memory-bank/`; change no files

## What to review

Spec: `docs/bugs/2026-12-19-hub-argocd-lacks-security-fixes-since-v3-5-5.md`.
Code: `scripts/plugins/argocd.sh` (`argocd_upgrade`, `_argocd_helm_deploy_release`, `_argocd_ensure_servicemonitors`), `scripts/etc/argocd/vars.sh`, `scripts/plugins/dev_hub.sh`, `scripts/etc/argocd/platform-ops/cve-scan.sh`.

## Questions

1. Is chart 10.10.5 with image v3.5.13 safe (release notes v3.5.6 to v3.5.13, CRDs, RBAC, Redis, config keys)?
2. Can the command still report success or "already at" wrongly, or stop half way without saying how to go back?
3. Which other path installs or re-renders Argo CD without the new tag (bootstrap, hub rebuild, ACG, dev hub, ServiceMonitors)?
4. Is each new test red on the current code or on its named mutant? Which existing test changes behaviour?
5. Missing files or contract readers?

## Files

- `docs/bugs/2026-12-19-hub-argocd-lacks-security-fixes-since-v3-5-5.md` (read only)
- `scripts/plugins/argocd.sh` (read only)
- `scripts/plugins/dev_hub.sh` (read only)
- `scripts/etc/argocd/platform-ops/cve-scan.sh` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
