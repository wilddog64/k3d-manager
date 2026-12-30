# An urgent alert waits five minutes and has only one way to the operator

**Status:** OPEN — spec rev 1 (Claude), 2026-12-29, for blind review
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

## Facts

- Alertmanager of the hub: v0.27.0 (`kubectl get alertmanager`, m5, 2026-12-29). It has its own Slack sender (`slack_configs`), so our webhook is not needed for this way.
- One template, one place that renders it: `scripts/etc/prometheus/alertmanager.yaml.tmpl`, `_observability_apply_alertmanager_config` in `scripts/plugins/observability.sh`. It reads Vault `secret/k3d-manager/alertmanager`.
- `make alertmanager-secret` writes this Vault entry as a whole: a further field in it would be lost at the next run. So the Slack address gets its own entry.
- An empty or broken `api_url` makes the whole configuration invalid. Then no alert goes out at all.
- An incoming webhook of Slack is bound to one place when it is made. The operator makes it for a direct message to themselves. It can post there and do nothing else, unlike the token of the bot.

## Fix

1. Template: a route for `delivery = urgent` as the first one after the Trivy route, with `group_wait: 30s`, `group_interval: 5m`, `repeat_interval: 4h`, to the receiver `urgent`. It matches a label and not the name of an alert: the public file says nothing about private rules.
2. Receiver `urgent`: the same e-mail block as `sms-critical` and one `slack_configs` block, both with `send_resolved: true`. The Slack block stands between two marker lines.
3. The renderer reads Vault `secret/k3d-manager/alertmanager-slack`, field `url`. If it is there and begins with `https://hooks.slack.com/services/` and holds only letters, digits, `/`, `_` and `-` after it, the block stays. If it is missing or has another form, the block between the markers is left out, one warning names the entry and not its value, and the text message still works.
4. The value never stands in arguments, in output or in a trace (`set -x`): as with the password of the mail today.
5. `make alertmanager-slack-secret`, on the hub: asks for the address with hidden input, checks its form, writes the entry. An empty input changes nothing and ends with an error.
6. The private rule gets the label `delivery: urgent`. That is a commit in the private repository, made by Claude and not by the worker.
7. `docs/guides/` (the guide of the alerts) and `CHANGELOG.md`.

## Contract readers

| What | Reader or writer | Change |
|---|---|---|
| `alertmanager.yaml.tmpl` | `scripts/plugins/observability.sh:195` | renders the new block |
| | `scripts/tests/plugins/alertmanager_config_secret.bats`, `scripts/tests/observability/test_alertmanager_notify_behaviour.py`, `scripts/tests/bin/test_alert_delivery_rule.py`, `scripts/tests/bin/test_orbstack_metrics.py:94`, `scripts/tests/plugins/dr_alert_rules.bats:19` | stay as they are; new tests beside them |
| Vault `k3d-manager/alertmanager` | `Makefile` `alertmanager-secret` (writer), `observability.sh` | none |
| Vault `k3d-manager/alertmanager-slack` | new target (writer), `observability.sh` | new |

## Tests

1. Behaviour, with the real Alertmanager v0.27.0 as in `test_alertmanager_notify_behaviour.py`: an alert with `delivery: urgent` reaches the mail sink and the Slack sink; its end too.
2. The same with a Slack sink that answers 500 and one that does not answer: the mail comes. And with a mail sink that is down: Slack comes.
3. `amtool config routes test`: `delivery=urgent` goes to `urgent`, also with `cluster=acg`; a critical alert without the label goes to `sms-critical` as before, with 5 minutes.
4. Without the Vault entry, and with four bad values (empty, `http://`, another host, a quote and a line break inside): the rendered file passes `amtool check-config`, has no Slack block, and one warning came.
5. The address is not in the output, in the trace and in the arguments of a stubbed `kubectl` and `curl`.
6. `make alertmanager-slack-secret`: empty and wrong input write nothing.

## Acceptance

```yaml
must:
  - an alert with delivery=urgent goes out after 30 seconds, as a text message and to Slack
  - each of the two ways works when the other one fails
  - without a Slack address everything works as before
must_not:
  - a missing or wrong Slack address stops any other alert
  - other critical alerts change their way or their waiting time
  - the Slack address is seen in output, arguments, traces or git
evidence:
  - id: UA-E1
    kind: offline
    proves: all must and must_not
    intent: Tests with the real alert program show both ways, each one also while the other is broken; planted errors are caught.
  - id: UA-E2
    kind: live
    proves: must 1, after the hub deploy
    intent: You get one TEST alert, within about a minute, as a text message and as a Slack message that only you can read.
interface:
  - label delivery=urgent on a rule
  - make alertmanager-slack-secret
```

## Rules

- Finish all numbers of Fix (not 6) and Tests before you end.
- No live call: no real Vault, Slack, mail or cluster. Never print a value that looks like an address of a webhook, also in fixtures: build it from parts.
- Do not commit, push or merge. If another file is needed, stop and say which.
- This Mac is used for other work too: tests one after the other with `nice -n 15`; no full `make test`.
