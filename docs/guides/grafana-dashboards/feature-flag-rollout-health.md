# Feature Flag Rollout Health (`flag-rollout-health`)

[← Grafana dashboards index](../grafana-dashboards.md)

Source: `scripts/etc/feature-flags/rollout-health-dashboard-configmap.yaml`. The `feature-flags` ApplicationSet deploys it to the ACG sandbox only.

| Panel | Expression | What it answers |
|---|---|---|
| Flag evaluations per second by variant | `sum by (flag, variant) (rate(basket_flag_evaluations_total[5m]))` | Which flag and variant the basket serves, and how quickly it evaluates them. |
| Fallback share (variant=default) | `(sum(rate(basket_flag_evaluations_total{variant="default"}[5m])) or vector(0)) / (sum(rate(basket_flag_evaluations_total[5m])) > 0)` | How often the basket used the default value because flagd gave no answer. Red at 1% or more. |
| flagd scrape up | `min(up{namespace="feature-flags", service="flagd"}) or vector(0)` | Whether Prometheus is scraping flagd. |
| flagd restarts (1h) | `sum(increase(kube_pod_container_status_restarts_total{namespace="feature-flags", container="flagd"}[1h]))` | Whether flagd restarted during the last hour. |
| GET /cart latency p50 and p95 by flag variant | `histogram_quantile(0.50/0.95, sum by (le, flag_variant) (rate(basket_cart_get_duration_seconds_bucket[5m])))` | Whether requests for one variant are slower. |
| GET /cart 5xx per second by flag variant | `sum by (flag_variant) (rate(basket_cart_get_duration_seconds_count{status_class="5xx"}[5m]))` | Whether one variant has more server errors. A `default` line also includes errors before flag evaluation. |

**No-data triage, in order:** check that the basket `ServiceMonitor` target is up; check that `basket_flag_evaluations_total` is present; then check flagd's `up` series.
