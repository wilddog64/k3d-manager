# Read-only kubeconfig for /ask

Every /ask agent uses a short-lived read-only hub credential. The operator applies its RBAC with `make ask-readonly-apply`, then creates the credential with `make ask-readonly-refresh`; `make ask-readonly-status` reports its state. After a hub rebuild, run `make ask-readonly-refresh` again to pick up the new API address. Deploy first, then apply and refresh promptly: /ask fails closed until the credential exists.

Fix requests diagnose the problem and propose a `/k3dm make fix-…` command for the operator to run. The model cannot make cluster changes with this credential.

The model can read its own short-lived token and pod logs, which may contain sensitive information. The Vault proxy rule permits unauthenticated GET requests on the Vault service, not only the seal-status path. Helm release status requires Secrets and is unavailable; use kubectl for ArgoCD applications instead of the ArgoCD CLI. Helm configuration remains readable. Codex's outer sandbox is enabled by default on macOS; when disabled or on another platform, it is unavailable. Codex can access its own login and use network clients under the outer profile. The token's hub API address is local to the hub. After a hub rebuild the credential may remain stale until the next refresh.
