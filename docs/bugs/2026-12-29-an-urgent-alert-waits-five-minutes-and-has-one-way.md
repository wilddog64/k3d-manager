# An urgent alert waits five minutes and has only one way to the operator

**Status:** OPEN — spec to be written
**Priority:** P2 (security track: an exposure is reported late; the text message works)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-09-23-alertmanager-null-root-route-silently-drops-warning-alerts.md — read by title, different cause
**Triage:** patch → v1.52.1 (operator, 2026-12-29: "yes" to "Should the open-port alert go out after 30 seconds, and also to a Slack place that only you can read?")
**Branch:** k3d-manager-v1.52.1

## What happened

A test alert with severity critical was sent on 2026-12-29, with the operator's yes. It arrived as a text message, but only after `group_wait: 5m` (`scripts/etc/prometheus/alertmanager.yaml.tmpl:11`, taken over by the route of critical alerts). It did not come to Slack. The text message goes as an e-mail through the gateway of the phone company, which we do not control.

## Decided

- Only urgent alerts go out after 30 seconds. Other critical alerts keep 5 minutes, so that problems that belong together come in one message (Opus 4.8, taken over by the operator's yes).
- They go to the text message and to Slack.
- The Slack place is read by the operator alone, because such an alert can name a private address.

## Direction of the fix

- The route matches a label `delivery="urgent"`, not the name of an alert: the public file then says nothing about private rules. The private rule sets the label.
- Its end is told soon too, not after 2 hours.
- To be proven before the spec is finished: how the Alertmanager of the hub posts to Slack (own Slack sender, or through the webhook, which can be down itself), and that a direct message of the bot reaches only the operator.
- When Slack fails, the text message still goes out, and the other way round.
- Readers of the file: the tests in `scripts/tests/plugins/alertmanager_config_secret.bats`, `scripts/tests/observability/`, `scripts/tests/bin/test_alert_delivery_rule.py`.
