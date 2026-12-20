# Review brief: Argo CD upgrade and field conflicts

Read-only blind review. Read `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md`, its capture, and the code it names (`scripts/plugins/argocd.sh:382-600`, `bin/cluster-up:1580-1625`, `scripts/plugins/hub_recovery.sh:165-185`, existing argocd tests). Do not run anything against a cluster.

Answer: verdict READY, READY WITH FIXES or NOT READY, then findings as BLOCKING, SHOULD or NIT with file:line. Look hardest at:

1. Can the trial apply miss a conflict that Helm then meets, or report one that Helm would not meet (hooks, CRDs, ServiceMonitors, field manager name, namespace)?
2. Can any secret value reach the terminal or a log through the rendered chart or the error text?
3. Accepting a `failed` release: which failed states must still be refused?
4. Does a fresh hub (`cluster-up`) still get the policy and the login without `argocd-rbac-cm.yaml`? Other readers or writers of that file or of the two labels?
5. Is the order of the live steps safe, also if External Secrets writes again between them?
6. Is each `must_not` red on the code before the fix? Missing tests?
