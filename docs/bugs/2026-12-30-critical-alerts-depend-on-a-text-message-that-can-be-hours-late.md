# Critical alerts have one way, the text message, and that can come nine hours late

**Status:** LIVE-VERIFIED — 2026-12-31: one marked test alert came in the mailbox, in the private Slack and as a text message, all in the minute it was sent (`ffdd8239`)
**Priority:** P2 (proposed; not below P2, because security alerts use this way)
**Introduced by:** pre-existing (receiver `sms-critical`)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.1
**Decided:** operator, 2026-12-30: "yes" to "Should critical alerts also go to your normal mailbox and your private Slack?"
**Branch:** `k3d-manager-v1.52.1`
**Fix commit:** ffdd82399f8a849e4f7ffaad149666ee6149c452
**Live evidence:** 2026-12-31 · run critical-three-ways-cw-e2-20261231 · env hub-m5 · scenario marked-critical-test-alert-arrives-three-ways · commit ffdd82399f8a849e4f7ffaad149666ee6149c452 · proves fix
**Evidence file:** [`docs/assets/2026-12-31-critical-alert-three-ways-live-cw-e2.txt`](../assets/2026-12-31-critical-alert-three-ways-live-cw-e2.txt)
**Intent approval words:** "yes" to "Do you approve these two checks, CW-E1 and CW-E2, so that Luna can build the extra ways for critical alerts?" (checks-2eafc409e2)
**Intent approved:** operator, 2026-12-30
**Prior art:** `docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md` — it gave alerts with `delivery=urgent` a second way; the other critical ones were left out

## What happened

Test alert UrgentDeliveryTest, 2026-12-30, hub, Alertmanager v0.27.0:

| Message | Hub sent it (Prometheus, `alertmanager_notifications_total`) | Slack | Text message |
|---|---|---|---|
| FIRING | 07:16 | 07:16 | the same minute (operator, UA-E2) |
| RESOLVED | 07:21 | 07:21 | **16:44** (operator's screenshot) |

No failed mail on the hub. So the delay came after the hub, in the mail or the e-mail gateway of the phone company, which nobody here controls. Which of the two is not known. This time it was only the message that the alert is over; the next one can be the alert.

Receiver `sms-critical` in `scripts/etc/prometheus/alertmanager.yaml.tmpl` has only this gateway: no Slack, no normal e-mail. `urgent` also goes to the operator's Slack.

## Change

1. **`scripts/etc/prometheus/alertmanager.yaml.tmpl`:** the receivers `sms-critical` and `urgent` get a second e-mail block to `${ALERTMANAGER_GMAIL_FROM}`, as `platform-warning` has it, with `send_resolved: true` and the same subject and text. `sms-critical` gets the comment line `# slack for urgent alerts` too.
2. **`scripts/plugins/observability.sh:226`:** the Slack block takes the place of the comment line in both receivers. All or nothing: when not both are replaced, the file stays without Slack and the warning comes. The two warnings say "critical and urgent alerts will use mail and text message only".
3. Address, Vault entry and the limit to the hub stay as they are. No new secret, no new outside party.
4. `docs/guides/alert-delivery.md` and the description in `grafana-dashboard-alertmanager-delivery.yaml:198`.

Not changed: routes, waiting times, names of the receivers, `platform-warning`, the dead-hub alert (it already sends a mail before the text message).

## Contract readers

| What | Readers | Change |
|---|---|---|
| receiver `sms-critical` | `test_alertmanager_notify_behaviour.py:217-294`, `test_kine_compaction_stalled.py:117`, `test_hub_watch.py:147`, `alertmanager_config_secret.bats:52-154`, `dr_alert_rules.bats:26`, `test_alertmanager_urgent_delivery.py` | name and routes stay; a test that counts the e-mails of this receiver counts two addresses |
| the comment line | `observability.sh:226`, `alertmanager_urgent_delivery.bats:27`, `test_alertmanager_urgent_delivery.py:47` | two places |

## Acceptance

```yaml
must:
  - a critical alert on the hub goes to the text message, the operator's mailbox and the private Slack place; its end too
  - an urgent alert goes to the same three
  - a warning goes to the mailbox only, as before
must_not:
  - one way that fails or hangs stops the other two
  - a missing or wrong Slack address stops the mail or the text message, or leaves Slack in only one of the two receivers
  - the Slack address reaches another cluster than the hub, the output, an argument or a trace
  - an alert of the sandbox that goes to the mailbox today becomes a text message or a Slack message
evidence:
  - id: CW-E1
    kind: offline
    proves: all must and must_not with the real Alertmanager v0.27.0 and stand-ins for mail and Slack; each must_not red with a planted mistake
    intent: A critical alert reaches you in three ways, and when one of them hangs, the other two still come.
  - id: CW-E2
    kind: live
    proves: must 1 on the hub with one marked test alert of severity critical, approved by the operator before; the times of all three are written down
    intent: One marked test alert arrives in your mailbox, in your private Slack and as a text message.
interface:
  - none
```

## Files

`scripts/etc/prometheus/alertmanager.yaml.tmpl`, `scripts/plugins/observability.sh`, `scripts/etc/argocd/platform-ops/grafana-dashboard-alertmanager-delivery.yaml`, `docs/guides/alert-delivery.md`, `scripts/tests/plugins/alertmanager_urgent_delivery.bats`, `scripts/tests/plugins/alertmanager_config_secret.bats`, `scripts/tests/observability/test_alertmanager_urgent_delivery.py`, `scripts/tests/observability/test_alertmanager_notify_behaviour.py`, `scripts/tests/bin/test_hub_watch.py`

## What not to do

- No test sends a real mail, text message or Slack message.
- No change of a waiting time: a critical alert still waits 5 minutes, an urgent one 30 seconds.
