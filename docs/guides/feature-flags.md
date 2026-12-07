# Feature flags

A feature flag is a named value that lets the basket choose between behaviors without changing its image. The first flag is `basket-cart-summary`; it has boolean `on` and `off` variants and defaults to `off`.

## Where flagd runs

Stage 1 runs flagd only on the ACG sandbox (`k3s-aws` app clusters). Its ApplicationSet provider selector is the stage switch. flagd lives under `scripts/etc/feature-flags/`, not `services/`, because it is sandbox infrastructure and must not be deployed by the shopping-cart services ApplicationSet to Hostinger.

## Basket configuration

The basket overlay adds an optional `envFrom` reference to `basket-feature-flags`. That ConfigMap supplies `FLAGD_HOST` and `FLAGD_PORT` in `shopping-cart-apps` on the sandbox. A basket restart is needed after the ConfigMap first appears, because Kubernetes reads `envFrom` when a pod starts. On clusters without the ConfigMap, the optional reference leaves the basket running without those settings.

## Rollout stages

| Stage | Clusters | Status |
|---|---|---|
| 1 | ACG sandbox (`k3s-aws`) | Implemented |
| 2 | Hostinger (`k3s-hostinger`) | Planned; requires an operator go |

To enable stage 2, add `k3s-hostinger` to the ApplicationSet provider list and add the matching `feature-flags` destination to the `platform` AppProject. Do this only after an operator go.

Flag changes are commits to `scripts/etc/feature-flags/flags.flagd.json`. The `k3dm-flag` command is planned for child D.
