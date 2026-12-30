# An urgent alert waits five minutes and has only one way to the operator

**Status:** LIVE-VERIFIED — `2b082c49` on `k3d-manager-v1.52.1`, 2026-12-30 (Luna; Claude added the guards of the renderer and the tests with the real Alertmanager); UA-E1 and UA-E2 passed
**Fix commit:** `2b082c49`
**Live evidence:** 2026-12-30 · run urgent-alert-ua-e2 · env hub · scenario UA-E2 · commit 3878adf7 · proves fix
**Evidence file:** [`docs/assets/2026-12-30-urgent-alert-live-ua-e2.txt`](../assets/2026-12-30-urgent-alert-live-ua-e2.txt)
**Priority:** P2 (security track: an exposure is reported late; the text message works)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Prior art:** docs/bugs/2026-09-23-alertmanager-null-root-route-silently-drops-warning-alerts.md — read by title, different cause
**Triage:** patch → v1.52.1 (operator, 2026-12-29: "yes" to "Should the open-port alert go out after 30 seconds, and also to a Slack place that only you can read?")
**Branch:** k3d-manager-v1.52.1
**Intent approved:** operator, 2026-12-30
**Approval words:** "approved", to "Do you approve UA-E1 and UA-E2 for the urgent alert?"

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

1. Template: a route for `delivery = urgent` directly after the Trivy route, with `group_wait: 30s`, `group_interval: 5m`, `repeat_interval: 4h`, to the receiver `urgent`. It matches a label and not the name of an alert: the public file says nothing about private rules.
2. Receiver `urgent` in the template: the same e-mail block as `sms-critical`, and the comment line `# slack for urgent alerts` at the place of the Slack block. So the template by itself is always valid and never holds a Slack block.
3. New file `scripts/etc/prometheus/alertmanager-urgent-slack.yaml.tmpl`: one `slack_configs` block with `send_resolved: true`. The text names alert, state, summary and description.
4. The renderer reads Vault `secret/k3d-manager/alertmanager-slack`, field `url`, **only for the hub** (`k3d-k3d-cluster`). The function also serves the ACG sandbox and Hostinger (`observability.sh:799`): these never read or get the address, their `urgent` goes by text message only.
5. The whole value must match `https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+`, tested on the whole text and not line by line. Then the block takes the place of the comment line. If the value is missing or has another form, the file stays without it, one warning names the entry and not the value, and all goes on.
6. No trace of a value: the function gets the guard that `observability_apply_private_overlay` has (`set +x`, put back at each end). Today it has none, so with `set -x` the password of the mail and the Vault token are printed: repaired with it. The address goes to other programs by environment or standard input only, never as an argument.
7. `make alertmanager-slack-secret` (and `.PHONY`), on the hub: reads the address with hidden input, also from a pipe, checks its form as in 5, writes the Vault entry. An empty or wrong input writes nothing and ends with an error. No copy in the Keychain: after a rebuild of Vault it is entered again, and until then the warning comes and the text message works.
8. The private rule gets the label `delivery: urgent`: a commit in the private repository, made by Claude and not by the worker.
9. `docs/guides/alert-delivery.md`, the description in `grafana-dashboard-alertmanager-delivery.yaml:198`, `CHANGELOG.md`.

## Contract readers

| What | Reader or writer | Change |
|---|---|---|
| `alertmanager.yaml.tmpl` | `scripts/plugins/observability.sh:195` | renders, adds the block |
| | `scripts/tests/plugins/alertmanager_config_secret.bats:50-73,119-125,144` | the place numbers of the routes go up by one; nothing else changes in them |
| | `scripts/tests/observability/test_alertmanager_notify_behaviour.py`, `test_kine_compaction_stalled.py`, `scripts/tests/bin/test_alert_delivery_rule.py`, `test_orbstack_metrics.py`, `scripts/tests/plugins/dr_alert_rules.bats`, `e2e_observability.bats` | stay green as they are, because the template is valid by itself |
| Vault `k3d-manager/alertmanager` | `Makefile:1418` and `:1452` (writers), `observability.sh` | none |
| Vault `k3d-manager/alertmanager-slack` | new target (writer), `observability.sh` | new |
| | `scripts/tests/lib/observability.bats:57,158,247`: the stubs also match the new path | a case for the new path before them |

## Files

`scripts/etc/prometheus/alertmanager.yaml.tmpl`, `scripts/etc/prometheus/alertmanager-urgent-slack.yaml.tmpl` (new), `scripts/plugins/observability.sh`, `Makefile`, `scripts/etc/argocd/platform-ops/grafana-dashboard-alertmanager-delivery.yaml`, `docs/guides/alert-delivery.md`, `docs/api/functions.md`, `CHANGELOG.md`, `scripts/tests/plugins/alertmanager_config_secret.bats`, `scripts/tests/plugins/alertmanager_urgent_delivery.bats` (new), `scripts/tests/observability/test_alertmanager_urgent_delivery.py` (new), `scripts/tests/lib/observability.bats`

## Tests

1. With the real Alertmanager v0.27.0, as in `test_alertmanager_notify_behaviour.py`: an alert with `delivery: urgent` reaches the mail sink and the Slack sink; its end too.
2. The same with a Slack sink that answers 500, and one that does not answer: the mail comes. With a mail sink that is down: Slack comes.
3. `amtool config routes test`: `delivery=urgent` goes to `urgent`, also with `cluster=acg`; a critical alert without the label goes to `sms-critical`, with `cluster=acg` to `platform-warning`, as before.
4. The times, read from the YAML: `urgent` 30s, 5m, 4h; the main route still 5m, 2h, 24h; `sms-critical` has no time of its own.
5. Each of these values by itself gives a file without a Slack block that passes `amtool check-config`, and one warning: no entry, empty, `http://`, another host, only the prefix, a quote inside, a good address followed by a line break and more text. A good value gives a file with the block that passes too.
6. For the contexts of ACG and Hostinger the entry is not read and no block is there, although a good value is in Vault.
7. The address, the mail password and the Vault token are not in the output, not in a trace (`set -x` before the call, and it is on again after it) and not in the arguments of any program that is called (stubs for `kubectl`, `curl`, `python3`, `jq`, `yq`, `sed`, `envsubst` write down their arguments). The same for `make alertmanager-slack-secret`.
8. `make alertmanager-slack-secret` from a pipe: empty and each wrong value of 5 write nothing; a good one writes once.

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
  - the Slack address reaches another cluster than the hub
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

- Finish all numbers of Fix (not 8) and Tests before you end.
- No live call: no real Vault, Slack, mail or cluster. Never print a value that looks like an address of a webhook, also in fixtures: build it from parts.
- Do not commit, push or merge. If another file is needed, stop and say which.
- This Mac is used for other work too: tests one after the other with `nice -n 15`; no full `make test`.
