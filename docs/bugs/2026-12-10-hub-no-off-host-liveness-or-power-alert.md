# Hub m5: no alert when it runs on battery or goes dark — alerting lives on the hub and dies with it

**Status:** LANDED — part 1, the watch from Hostinger, 2026-12-30 (79daba6a, b7539b95); found in the 2026-12-10 power-loss incident; installed on the hub and on Hostinger 2026-12-30, DH-E3 seen
**Priority:** P2 (proposed; Neon classifies) — a full hub outage went unnoticed for 4.5 h (and 14.7 h on battery before it)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Hub power loss and full outage go completely unalerted because alerting dies with the hub."
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Branch:** `k3d-manager-v1.52.1`
**Waiting on:** live check — since 2026-12-30 (DH-E2 on 2027-01-01: the e-mail came after 20 minutes and the alert ended by itself; the text message was sent after 35 minutes and did not arrive, see `2027-01-01-critical-alerts-of-hostinger-have-only-the-text-message.md`)
**Intent approved:** operator, 2026-12-30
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

## Spec, rev 3 (Claude, 2026-12-30), part 1: the sign of life

**Policy choice:** operator, 2026-12-30, "sure" to e-mail after about 20 minutes and a text message after about 35.
**Security lead, 2026-12-30:** direction right; its three conditions are in this spec.
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude; **Risk:** medium, the program only reads and sends two numbers.
Part 2, later: Hostinger cannot read its secrets (child a of the old draft, without the probe). Not in this build.

### Facts

- Alertmanager on the hub is 0.27.0 (`127.0.0.1:19093`, no login; read 2026-12-30T17:07Z). `GET /api/v2/alerts?filter=alertname%3D%22Watchdog%22` gives one alert with `status.state` `active`, `updatedAt` 32 s old, `endsAt` in the future.
- **Correction of rev 2:** `alertmanager_notifications_failed_total` moves only after Alertmanager gives up, which can be hours. `alertmanager_notification_requests_failed_total{integration}` moves at each refused attempt (`notify/notify.go` at v0.27.0, `RetryStage.exec`). Both request counters go back to zero at a restart and when the settings are loaded again.
- The receiver writes `push_time_seconds` for each group by its own clock (README of pushgateway). So the hub sends no time, and a wrong clock on the hub does no harm.
- The receiver is `ClusterIP` (`kube-prometheus-stack-acg-values.yaml:99-103`) and reached over `127.0.0.1:9091` on the hub (`scripts/lib/providers/k3s-hostinger.sh:750-757`).
- Routes (`alertmanager.yaml.tmpl`): `severity=critical` with `cluster=hub` goes to `sms-critical` after 5 minutes, `severity=warning` to e-mail after 10.

### Change

1. `scripts/lib/hub_heartbeat.py` (new, standard library only) and `bin/k3dm-hub-heartbeat` (new, thin). One run:
   1. The file `machine-role` (as in `bin/k3dm-require-role`) must say exactly `hub`. Else exit 1 and nothing is sent. `K3DM_ALLOW_LOCAL_HUB` is not looked at: a second Mac that sends would hide a dead hub.
   2. Reads the `Watchdog` alert and the two request counters from `http://127.0.0.1:19093`, 5 seconds each, no redirect, no proxy.
   3. For each integration it keeps `total`, `failed` and `blocked` in a state file (0600, replaced in one step). `failed` higher than before: blocked. `total - failed` higher and `failed` the same: not blocked. A counter lower than before (restart), or no state yet: not blocked, new start values.
   4. Sends `POST http://127.0.0.1:9091/metrics/job/k3dm-hub-alive` with the fixed body `k3dm_hub_alive 1`. Always, also when step 2 failed.
   5. Sends `.../job/k3dm-hub-alerts` with `k3dm_hub_alerts_work 1`, only when the Watchdog is `active`, its `updatedAt` is less than 5 minutes old and not in the future by more than 1 minute, both counters were read, and no integration is blocked. Any error, missing field or unknown form: not sent, one line in the log.
   6. Exit 0 when "alive" was accepted (200 or 202), else 1. The addresses are constants; no argument and no variable of the environment changes them. Tests call the function in the library with other ports.
2. `scripts/etc/launchd/com.k3d-manager.hub-heartbeat.plist.tmpl` (new): every 60 seconds, as the user, log `hub-heartbeat.log`. `make install-hub-heartbeat` (refuses when the role is not `hub`) and `make uninstall-hub-heartbeat`, both like `install-power-watch`. One line in `scripts/etc/machine/hub-singletons.list` before `cloudflare-tunnel`.
3. `scripts/etc/prometheus/hub-watch/rules.yaml` (new `PrometheusRule` `hub-watch`, namespace `monitoring`, label `release: acg-kube-prometheus-stack`). A folder of its own, because `rules-acg` also goes to the sandboxes.

| Alert | True when | For | Labels |
|---|---|---|---|
| `HubSilent` | "alive" is older than 600 s | 0 | `severity: warning`, `cluster: hub` |
| `HubSilent` | older than 1800 s | 0 | `severity: critical`, `cluster: hub` |
| `HubAlertsNotDelivered` | "alerts" is older than 600 s and "alive" is not | 0 | `severity: warning`, `cluster: hub` |
| `HubAlertsNotDelivered` | older than 1800 s and "alive" is not older than 600 s | 0 | `severity: critical`, `cluster: hub` |
| `HubHeartbeatMissing` | one of the two groups does not exist | 15m | `severity: warning`, `cluster: hub` |

   Ages are `time() - push_time_seconds{job="k3dm-hub-alive"}` and `{job="k3dm-hub-alerts"}`. The text of `HubSilent` says that a broken link to Hostinger looks the same as a dead hub.
4. `bin/k3dm-hub-watch apply|status|remove` (new) and `make hub-watch`, `hub-watch-status`, `hub-watch-remove`: puts this one file on the context `ubuntu-hostinger`, a constant, and refuses when the context is not there. Run by the operator only.
5. `docs/howto/hub-offsite-watch.md` (new): what each message means, install, a planned stop (a silence on Hostinger), and the limits below. The changelog line is written by Claude after the landing.

### Limits, to be said in the guide

- "Alive" means not dead. It does not mean not broken into: any program on the hub that can reach `127.0.0.1:9091` can send both signs.
- Hostinger and the hub both down, or the mail account that both use is blocked: nobody is told.
- Mail that is refused is seen at the next message that Alertmanager tries to send, not before.
- A second failure within 2 hours after the first one can reach the phone late, because Alertmanager still holds the group (`group_interval`).

## Files

| File | Item |
|---|---|
| `bin/k3dm-hub-heartbeat`, `scripts/lib/hub_heartbeat.py` | 1 |
| `scripts/etc/launchd/com.k3d-manager.hub-heartbeat.plist.tmpl`, `scripts/etc/machine/hub-singletons.list`, `Makefile` | 2, 4 |
| `scripts/etc/prometheus/hub-watch/rules.yaml`, `bin/k3dm-hub-watch` | 3, 4 |
| `docs/howto/hub-offsite-watch.md` | 5 |
| `scripts/tests/bin/test_hub_heartbeat.py`, `scripts/tests/bin/test_hub_watch.py`, `scripts/tests/bin/hub_heartbeat_install.bats` | tests |

If an inventory test names another file in which a new program or guide must be listed, add that line and report it.

## What NOT to do

- No request to a real port 9091, 19093 or 6443, and no `kubectl` or `launchctl` against a real system, in a test or by hand. No change of the receiver, the forward or Alertmanager.
- No commit and no push.

## Contract readers

- Port 9091 on the hub: writer `k3s-hostinger.sh:750-757`, unchanged; new user `hub_heartbeat.py`. **It must stay bound to `127.0.0.1`.** Port 19093: writer `com.k3d-manager.alertmanager-port-forward.plist.tmpl`, unchanged; new reader the same program.
- Service `prometheus-pushgateway` on Hostinger: **must stay `ClusterIP`, never an ingress.** Otherwise anybody could send a sign of life. Writer `scripts/plugins/observability.sh:848-860`; a test pins both.
- Job names `k3dm-hub-alive` and `k3dm-hub-alerts`: writer `hub_heartbeat.py`, reader `hub-watch/rules.yaml`; a test compares them.
- `HubExternallyUnreachable` and `make hub-watch` of the older plans `v1.50.0-hub-offsite-watch-a-hostinger.md` and `v1.55.0-hostinger-offsite-hub-watch.md`: never built; the names of the make targets are used here.

## Acceptance

```yaml
must:
  - a hub that stops sending is reported by e-mail after about 20 and by text message after about 35 minutes
  - a hub that runs but whose alerts do not get out is reported in the same times, with a different name
  - after the hub is back, or a later message got through, the report ends by itself
  - no sign at all for 15 minutes gives an e-mail
must_not:
  - '"alerts work" is sent when Watchdog is missing, silenced or older than 5 minutes, when an attempt was refused and none got through after it, or when Alertmanager gives an error or an unknown answer'
  - a machine whose role is not hub sends anything, also with K3DM_ALLOW_LOCAL_HUB=1
  - text, labels or names from Alertmanager are in what is sent
  - a variable of the environment (any `K3DM_*`, `http_proxy`, `ALL_PROXY`) or an argument changes the two addresses of the program in `bin/`
  - the receiver or its forward can be reached from outside of the cluster and the hub
  - the program needs root, a password or a right in a cluster
evidence:
  - id: DH-E1
    kind: offline
    proves: must 1 to 4 with promtool and the routes of the template; must_not 1 to 6 with stand-in servers fed by the answers read on the hub, each red with a planted fault
    intent: If the hub dies, or runs but its alerts are stuck, Hostinger tells you by e-mail and later by text message, and it never says all is well without a check.
  - id: DH-E2
    kind: live
    proves: must 1 and 3; the operator stops the program on the hub for 40 minutes at a time of their choice
    intent: You stop the sign of life once on purpose, and you get the e-mail and then the text message.
  - id: DH-E3
    kind: live
    proves: must_not 1 on the hub, read only, after the install
    intent: On the real hub both signs arrive each minute while all is well.
interface:
  - bin/k3dm-hub-heartbeat
  - make install-hub-heartbeat | uninstall-hub-heartbeat
  - make hub-watch | hub-watch-status | hub-watch-remove
```
