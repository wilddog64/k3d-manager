# Critical alerts have one way, the text message, and that can come nine hours late

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; not below P2, because security alerts use this way)
**Introduced by:** pre-existing (receiver `sms-critical`)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-30
**Prior art:** `docs/bugs/2026-12-29-an-urgent-alert-waits-five-minutes-and-has-one-way.md` — it gave alerts with `delivery=urgent` a second way; the other critical ones were left out

## What happened

Test alert UrgentDeliveryTest, 2026-12-30, hub, Alertmanager v0.27.0:

| Message | Hub sent it (Prometheus, `alertmanager_notifications_total`) | Slack | Text message |
|---|---|---|---|
| FIRING | 07:16 | 07:16 | the same minute (operator, UA-E2) |
| RESOLVED | 07:21 | 07:21 | **16:44** (operator's screenshot) |

No failed mail on the hub. So the delay came after the hub, in the mail or the e-mail gateway of the phone company, which nobody here controls. Which of the two is not known. This time it was only the message that the alert is over; the next one can be the alert.

Receiver `sms-critical` in `scripts/etc/prometheus/alertmanager.yaml.tmpl` has only this gateway: no Slack, no normal e-mail. `urgent` also goes to the operator's Slack.

## Fix options

1. `sms-critical` also sends to the operator's own mailbox and to the Slack address of `urgent`. The text message stays as a third way.
2. A push service made for alerts in place of the gateway: a new outside party, so a policy choice.
