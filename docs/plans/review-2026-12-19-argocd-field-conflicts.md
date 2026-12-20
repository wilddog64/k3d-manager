# Review brief: Argo CD upgrade and field conflicts

**Status:** review brief, 2026-12-19
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`, read only
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for spec reviews; no separate go was asked for this one)
**Note:** review only; the spec's own evidence intents go to the operator after this review.
**Reviewer role:** blind, read-only; do not read `memory-bank/`; change no files.

Read-only blind review. Read `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md`, its capture, and the code it names (`scripts/plugins/argocd.sh:382-600`, `bin/cluster-up:1580-1625`, `scripts/plugins/hub_recovery.sh:165-185`, existing argocd tests). Do not run anything against a cluster.

Answer: verdict READY, READY WITH FIXES or NOT READY, then findings as BLOCKING, SHOULD or NIT with file:line. Look hardest at:

1. Can the trial apply miss a conflict that Helm then meets, or report one that Helm would not meet (hooks, CRDs, ServiceMonitors, field manager name, namespace)?
2. Can any secret value reach the terminal or a log through the rendered chart or the error text?
3. Accepting a `failed` release: which failed states must still be refused?
4. Does a fresh hub (`cluster-up`) still get the policy and the login without `argocd-rbac-cm.yaml`? Other readers or writers of that file or of the two labels?
5. Is the order of the live steps safe, also if External Secrets writes again between them?
6. Is each `must_not` red on the code before the fix? Missing tests?

## Files

- `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md` (read only)
- `docs/captures/2026-12-19-argocd-field-conflict-trial/README.md` (read only)
- `scripts/plugins/argocd.sh`, `scripts/plugins/hub_recovery.sh`, `bin/cluster-up`, `scripts/etc/argocd/values.yaml.tmpl` (read only)

## Output

A verdict (READY / READY WITH FIXES / NOT READY), then numbered findings, blocking first, each with file:line and the smallest fix.
