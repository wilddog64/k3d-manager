# tw-stock-demo removed from the hub

The operator chose to remove this demo from the hub because its `wilddog64/tw-stock-demo` source is private and the hub copy must not receive a GitHub key. The ApplicationSet is retained at `scripts/etc/argocd/disabled/tw-stock-demo.yaml`; files in `disabled/` are not applied by bootstrap.

To install it again, move the file back to `scripts/etc/argocd/applicationsets/tw-stock-demo.yaml`, restore the `_argocd_seed_stock_demo_postgres` call in `deploy_argocd_bootstrap`, and give ArgoCD an approved way to read the private repository. The operator's current rule is that this demo receives no GitHub key and no KGI key, so resolve repository access without adding either key to the hub demo.

The ApplicationSet ignores the fields Kubernetes fills in on the Postgres StatefulSet's volume claim template, so the app does not show OutOfSync after every sync.

ESO reads `secret/stock-demo/postgres` from Vault through `vault-backend`. The hub's `LDAP_VAULT_POLICY_PREFIX` must include `stock-demo`; the default includes it. The key holds the database owner password and a separate Grafana read-only password. The `monitoring` namespace receives only the read-only password, which provisions the `tw-stock-pg` Grafana datasource as `grafana_ro`.

On a rebuilt or existing hub, run:

```bash
./scripts/k3d-manager deploy_tw_stock_demo_prereqs --confirm
```

This updates the ESO reader role and Kubernetes auth configuration, seeds missing Vault fields without rotating existing values, and applies the platform AppProject. The bootstrap no longer seeds this demo.

To bump the demo version, review and replace the 40-character commit SHA in the ApplicationSet with the desired landed commit. The backfill Job is a Sync hook, so a version bump and sync runs it again.

A Degraded `hub-tw-stock-demo` (for example, a failed CronJob run or unavailable Postgres) stops `make hub-deploy` at `appsets-reapply`. Fix the demo, then rerun the promote. A failed backfill hook fails that sync operation rather than the app's health; the next sync recreates the hook Job.

## Rollback

1. Remove the ApplicationSet with `kubectl -n cicd delete applicationset tw-stock-demo`. Its preserve-on-deletion policy keeps the namespace, PVC, Secrets, and workloads.
2. Run `make hub-rollback` if the platform reference also needs to go back. That command alone leaves the ApplicationSet in place and its missing second source will report `ComparisonError` while workloads continue running.
3. To remove the demo entirely, delete namespace `stock-demo` and run `kubectl -n monitoring delete externalsecret,secret tw-stock-demo-grafana-datasource`. The Vault key and policy prefix may remain unused.
