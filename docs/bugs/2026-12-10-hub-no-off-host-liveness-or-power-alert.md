# Hub m5: no alert when it runs on battery or goes dark — alerting lives on the hub and dies with it

**Status:** OPEN — found in the 2026-12-10 power-loss incident
**Priority:** P2 (proposed; Neon classifies) — a full hub outage went unnoticed for 4.5 h (and 14.7 h on battery before it)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Hub power loss and full outage go completely unalerted because alerting dies with the hub."
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Branch:** `k3d-manager-v1.52.1`
**Waiting on:** spec — since 2026-12-27 (design rev 2 below, 2026-12-30, is with the security lead)
**Prior art:** not run (embeddings credential unavailable this session; exact-slug glob found no match)

## What happened

m5 ran on battery from 2026-12-10T00:26Z (80%) until it shut down at 15:07Z (1%), then stayed dark until 19:43Z.
Nothing alerted at either stage; the operator found it by chance. Hostinger's secret store failed at 15:26Z (Vault
unreachable) and nothing alerted on that either. Incident: `docs/issues/2026-12-10-hub-m5-power-loss-incident.md`.

## Cause

Alertmanager, Grafana alerting, the webhook and Slack notices all run on m5, so a dead hub cannot report itself.
There is no off-host check that notices the hub has stopped reporting, and nothing watches the power source.

## Direction (for the fix spec)

- Layer 1 howto: [laptop power watch](../howto/laptop-power-watch.md).

- Off-host liveness: something not on m5 expects a regular heartbeat from the hub and alerts Slack when it stops
  (e.g. a dead-man's-switch from the existing heartbeat, checked from Hostinger or another host).
- Power: a hub-side check of `pmset -g batt` that alerts on battery power and again below a threshold, while the hub
  can still send.
- Cross-cluster: alert when Hostinger's `ClusterSecretStore vault-backend` is not ready for more than a few minutes.

## Tests that the repair must pass (2026-12-29, idea from a reader of the LinkedIn post)

1. The hub is taken down on purpose, in an agreed window: an alert arrives by a way that does not use the hub.
2. The hub stays up and answers its health check, but its alerts are blocked: something outside notices the silence and says so.

The second one is the harder one: a health check alone passes there. Both are live checks; the operator approves the time.

## Design for the spec, rev 1 (Claude, 2026-12-30) — replaced by rev 2 below

Base: the draft [`v1.50.0-hub-offsite-watch.md`](../plans/v1.50.0-hub-offsite-watch.md) with its child a (Hostinger), and the 21 findings in [`2026-12-10-hub-offsite-watch-neon-review.md`](../assets/2026-12-10-hub-offsite-watch-neon-review.md), which were never folded in. Child b (an agent whose program is missing) is a repair of its own and not part of this.

Decided: operator, 2026-12-30, "sure" to "Is an e-mail after about 20 minutes and a text message after about 35 minutes right for a hub that is down?"

| Case | Who notices | How |
|---|---|---|
| Hub off, asleep, or not reachable | Hostinger | probe of two public endpoints, as in child a (test 1) |
| Hub answers, but its alerts do not get out | Hostinger | the signal below stops (test 2) |
| Hostinger cannot read its secrets from the hub | Hostinger | state of its secret store, as in child a |

The signal, a proposal:

1. A rule on the hub is always firing, but only while the e-mails of Alertmanager go out (no new `alertmanager_notifications_failed_total` for e-mail). Alertmanager sends it to the webhook of the hub every few minutes. `Watchdog` fires always already, but goes to the receiver `null` (read on the hub, 2026-12-30).
2. The webhook keeps only the time of the last one. One path without login answers 200 while it is fresh, else 503, and nothing more: no text, no time, no name.
3. Hostinger probes this path as a third target with its own alert, so that "hub is dark" and "hub is silent" are two different messages.

So the rules, Alertmanager and the way out to the webhook are proven each time, and the e-mail way by its error counter.

Limits, to be said in the guide: Hostinger and hub both down; the mail account that both use is blocked; the webhook alone is down (reported as "silent", the text must say so).

Security lead, 2026-12-30, for the spec:

- must: only the prober of Hostinger can reach the path (a rule at Cloudflare, not a token), and it has a rate limit. First to confirm: the address that Hostinger sends from is stable; if not, Cloudflare Access.
- must_not: the path without login can write or refresh the time of the last signal. Offline test: POST and PUT to it change nothing. Only the way of Alertmanager with its login writes it.
- The prober is a new object on Hostinger; its target stands in the private overlay.

Open: facts about Hostinger are from 2026-12-10 and must be read again by someone who may go there.

## Design, rev 2 (Claude, 2026-12-30): the hub sends a sign of life, nobody asks from outside

This takes the place of the design above. Reasons: Prometheus, Argo CD and later the webhook leave the public tunnel, so a probe from outside would lose its targets; and a new public path needs a rule at Cloudflare, a rate limit and a stable address of the sender. None of this is needed when the hub sends.

1. A small program on the hub, started every minute by launchd, reads Alertmanager on the hub itself (`127.0.0.1:19093`).
2. It sends two times to the metric receiver of Hostinger, over the forward that is there already (`127.0.0.1:9091` on the hub, `scripts/lib/providers/k3s-hostinger.sh:750-757`; Hostinger's Prometheus reads this receiver, `kube-prometheus-stack-acg-values.yaml:97-100`):
   - "alive": always.
   - "alerts work": only when `Watchdog` is active and was renewed in the last 5 minutes (so rules and the way to Alertmanager work), and no message was refused since the last look (`alertmanager_notifications_failed_total`).
3. Rules on Hostinger compare both times with the clock:

| Case | Rule | E-mail | Text message |
|---|---|---|---|
| Hub off, asleep, no network, or the link is broken | "alive" is older than 10 minutes, at 30 minutes critical | about 20 min | about 35 min |
| Hub runs, its alerts do not get out | "alive" is fresh, "alerts work" is older than 10 minutes, at 30 minutes critical | about 20 min | about 35 min |
| No sign of life was ever received, or the receiver lost it | the value is missing for 15 minutes | about 25 min | no |
| Hostinger cannot read its secrets | as in child a | about 15 min | no |

Not needed any more: blackbox exporter on Hostinger, public path, rule at Cloudflare, login for Alertmanager at the webhook.

Read on the hub, 2026-12-30: `Watchdog` active, last renewed 100 s before the look; failed counters all 0; port 9091 answers 200.

Limits: a broken link looks like a dead hub, the text must say so; a blocked mail account is seen at the first refused message, not before; Hostinger and hub both down stays unseen.
