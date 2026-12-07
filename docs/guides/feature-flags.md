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

Flag changes are commits to `scripts/etc/feature-flags/flags.flagd.json`.

## Changing a flag

On a clean tree, change one flag at a time with `make flag-set FLAG=basket-cart-summary VARIANT=on REASON="why"` or `bin/k3dm-flag set basket-cart-summary on --reason "why"`. For a reason containing `$`, pass `REASON` in the environment or use `bin/k3dm-flag` directly: make expands `$` in command-line variable values.

The command edits the flag file and prints a suggested commit, then stops. Review the diff and commit one flag change at a time. The commit has `Flag`, `Old-Variant`, `New-Variant` and `Reason` trailers. Read the history with:

```sh
git log --format='%h %(trailers:key=Flag,valueonly) %(trailers:key=Old-Variant,valueonly)->%(trailers:key=New-Variant,valueonly) %(trailers:key=Reason,valueonly)' -- scripts/etc/feature-flags/flags.flagd.json
```

Nothing changes in the cluster until the commit is pushed and Argo syncs.

## Reading the rollout-health dashboard

The sandbox Grafana dashboard is **Feature Flag Rollout Health** (`flag-rollout-health`). Its panels answer:

- **Flag evaluations per second by variant:** which flag and variant the basket serves, and how quickly it evaluates them.
- **Fallback share:** how often the basket used its default value because flagd gave no answer. The default is flag off.
- **flagd scrape up:** whether Prometheus is scraping flagd.
- **flagd restarts (1h):** whether flagd restarted during the last hour.
- **GET /cart latency p50 and p95 by flag variant:** whether requests for one variant are slower.
- **GET /cart 5xx per second by flag variant:** whether one variant has more server errors. A 5xx recorded under `default` can be a cart service error that happened before the flag was evaluated, so it does not by itself mean the flag caused the error.

The basket is scraped by the `basket-flags-metrics` ServiceMonitor. If `basket_*` series are missing, check that ServiceMonitor target first.
