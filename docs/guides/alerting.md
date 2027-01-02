# Alerting Guide

The Argo CD CVE scan publishes the running version's HIGH and CRITICAL counts and
compares them with the newest chart. ArgoCDUpgradeRemovesCVEs emails when the
newest version removes at least one serious CVE; upgrade the hub by hand, then
confirm the alert resolves. ArgoCDCVEScanStale means no successful scan report
arrived for 36 hours. ArgoCDCVEScanNeverRan means no successful scan has ever
reported in 48 hours. A failed scan is reported by the existing KubeJobFailed
alert; check the argocd-cve-scan Job logs and Pushgateway.

Alertmanager uses a default-deny route tree. The root route sends unmatched alerts to
`null`, so a new PrometheusRule is not delivered until it is `severity: critical`,
`severity: warning` (the catch-all warning route to `platform-warning`) or added to an explicit
child-route matcher.

## Receivers

- `null` discards alerts. It is the root default and also intentionally receives
  `TrivyCriticalVulnerabilityDetected` before the critical route.
- `sms-critical` sends `severity = critical` alerts to the configured SMS gateway and the
  operator's mailbox. Text messages can be hours late, so rely on the mailbox for critical alerts.
- `sms-critical` sends a resolved text naming the alert and where it recovered, as well as the
  initial firing text. The `platform-warning` email receiver also names resolved alerts.
- `platform-warning` emails the operator's `ALERTMANAGER_GMAIL_FROM` mailbox for the
  explicitly allowlisted warning alerts: `KubeJobFailed`, `KubeJobNotCompleted`,
  `E2EVerificationFailing`, `E2EVerificationStale`, `DRDrillFailed`, `DRDrillStale`,
  `OrbStackUpdateAvailable`, and `PrometheusDuplicateTimestamps`.
  A final catch-all route also sends any other `severity = warning` alert to `platform-warning`, with a slower
  cadence (`group_wait` 10m, `repeat_interval` 72h).
- ACG sandbox criticals email through `platform-warning`; only hub criticals text through
  `sms-critical`.

Child routes are first-match. The ACG sandbox critical route must remain before the
general `severity = critical` SMS route.

## Triage

| Symptom | Check |
|---|---|
| Alert fires in Prometheus but no notification arrives | Check the Alertmanager route matcher and receiver, not the Prometheus rule. An unmatched alert that is not critical or warning falls through to the root `null` receiver; a warning alert not on the allowlist goes to `platform-warning` through the catch-all warning route. |
| A critical alert is not sent by SMS | Check that the `severity = critical` route remains before later child routes. |
| A platform warning has no email recipient | Check `ALERTMANAGER_GMAIL_FROM` and the rendered `platform-warning` receiver. |
| `HostPodIPPoolHigh` fires | On Hostinger run `sudo /usr/local/sbin/k3dm-cni-ipam-sweep --dry-run` and check `systemctl status k3dm-cni-ipam-sweep.timer`; inspect the reservation count and stale files. |
| `HostPodIPAllocationFailing` fires | Check the Hostinger k3s journal for `no IP addresses available`, run the sweep dry-run, and confirm new pods can start after stale reservations are removed. |
| `HostCniIpamSweepStale` fires | Check the timer, the sweep state file, Hermes, and the hub Pushgateway port-forward; verify `mode=apply` and a recent `last_run`. |
| `HostCniIpamOrphanNotReclaimed` fires | On Hostinger run `sudo /usr/local/sbin/k3dm-cni-ipam-sweep --dry-run`; the `SKIP` lines name the IPs. Find the pod with `kubectl get pods -A -o wide`, then delete or restart it so its sandbox is recreated. The sweep never removes these itself. |

## Verification

From the repository root, verify the focused configuration suite and documentation links:

```bash
bats scripts/tests/plugins/alertmanager_config_secret.bats
make test
make check-doc-links
make test-alertmanager-behaviour
```

To re-render and apply only the hub Alertmanager Secret after changing the template, use
`make alertmanager-config`. To apply the same repository configuration to Hostinger, use
`make alertmanager-config CONTEXT=ubuntu-hostinger`. The command reads the Alertmanager credentials
from Vault and never prints the rendered configuration. Hostinger receives the SMS gateway and mail
configuration; the Hub-only Slack address is not read for that context. Text messages can be hours
late, so rely on the mailbox for critical alerts.
Run both commands on the hub, also after a change of the mail password or an address in Vault: until
then each cluster keeps the old one.

The operator verifies the deployed route tree and a delivered `KubeJobFailed` email after
deployment; this guide covers the repository-side checks only. The behaviour test renders the
real template with dummy recipients, rewrites email delivery to a local HTTP sink, scales only
the test timers, and runs Alertmanager v0.27.0 in Docker. It never sends real email or SMS.
