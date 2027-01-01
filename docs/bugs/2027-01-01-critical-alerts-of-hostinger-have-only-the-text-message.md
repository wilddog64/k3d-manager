# A critical alert of Hostinger still has only one way, the text message

**Status:** OPEN — found by the live check DH-E2
**Priority:** P2 (proposed)
**Introduced by:** ffdd8239 (the second way was added for all clusters, but only the hub got it)
**Should have been caught by:** deploy step
**Introducing change reviewed:** unknown
**Branch:** `k3d-manager-v1.52.1`
**Waiting on:** operator decision — since 2027-01-01
**Prior art:** `docs/bugs/2026-12-30-critical-alerts-depend-on-a-text-message-that-can-be-hours-late.md` (by hand) — the same fault, repaired on the hub only

## What happened

DH-E2, 2027-01-01: the operator stopped the sign of life of the hub for 44 minutes.

| Step | Minutes after the last sign | Seen |
|---|---|---|
| warning, e-mail | 20 | in the mailbox |
| critical, text message | 35 | sent by Hostinger, accepted by Gmail, in its "Sent" folder; not on the phone 10 minutes later, no error mail |
| end of the alert, after the sign was back | 1 to 2 minutes after the start | no alert left in Alertmanager |

So the watch works, and the last part of the way, the e-mail gateway of the phone company, failed or is late, as on 2026-12-30 (then Gmail wrote "temporary problem delivering").

## Cause

- The running configuration of Alertmanager on Hostinger has one address in `sms-critical`: the gateway. `scripts/etc/prometheus/alertmanager.yaml.tmpl` has two since ffdd8239, the gateway and the mailbox.
- `make alertmanager-config` is fixed to the hub (`scripts/plugins/observability.sh:253-255`). For Hostinger there is only `deploy_observability_acg` (`:799`, `:837`), the whole monitoring. So nobody brought the change there, and no step said so.

## Proposed change

1. `make alertmanager-config CONTEXT=ubuntu-hostinger`: the same function for a named context from a fixed list (hub, Hostinger); the hub stays the default. No Slack address goes to Hostinger, as today (`:215`).
2. A read-only check says when the receivers that run on a cluster differ from the template, without an address in the output.
3. `docs/howto/hub-offsite-watch.md` and `docs/guides/alert-delivery.md`: the text message can be hours late; the mail is the way to trust.

Not solved by this: a fast way to the phone that does not use the gateway. That is a choice of the operator.
