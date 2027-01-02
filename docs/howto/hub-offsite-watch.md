# Hub offsite watch

The hub sends two Pushgateway groups to Hostinger once a minute. The Hostinger PrometheusRule at
`scripts/etc/prometheus/hub-watch/rules.yaml` turns missing signals into e-mail and, for critical
alerts, a text message through Alertmanager. Critical alerts also go to the operator's mailbox;
text messages can be hours late, so trust the mail for delivery.

## Messages

- **HubSilent (warning):** Hostinger has not received `k3dm-hub-alive` for 10 minutes. The critical
  alert starts after 30 minutes. A broken link to Hostinger looks the same as a dead or sleeping hub.
- **HubAlertsNotDelivered (warning):** the alive signal is fresh but `k3dm-hub-alerts` has not been
  renewed for 10 minutes. The critical alert starts after 30 minutes. Check the hub's Alertmanager,
  its notification counters, and the link to Hostinger.
- **HubHeartbeatMissing (warning):** one of the two groups has never arrived, or Pushgateway lost it,
  for 15 minutes. This sends e-mail only.

The warning route waits 10 minutes and the critical route waits 5 minutes. So the e-mail arrives after
about 20 minutes and the text message after about 35. The report ends by itself when the sign is back.

## Install and check

On the hub, run:

```sh
make install-hub-heartbeat
```

This installs and loads a user LaunchAgent that runs once a minute. Its log is
`~/.local/share/k3d-manager/logs/hub-heartbeat.log`. On a machine with the repository checkout,
apply the Hostinger rule and check it with:

```sh
make hub-watch
make hub-watch-status
```

Bring the alert settings to Hostinger. Run this on the hub, because it reads the hub's Vault:

```sh
make alertmanager-config CONTEXT=ubuntu-hostinger
```

The command requires the `ubuntu-hostinger` kubectl context. To remove the Hostinger rule, run
`make hub-watch-remove`. To stop and remove the hub LaunchAgent, run `make uninstall-hub-heartbeat`.

## Planned stop

Before you stop the hub for longer than 10 minutes, set a silence in the Alertmanager of Hostinger:

1. `kubectl --context ubuntu-hostinger -n monitoring port-forward svc/acg-kube-prometheus-stack-alertmanager 19094:9093`
2. Open `http://127.0.0.1:19094/#/silences/new`, set the matchers `cluster="hub"` and
   `alertname=~"Hub.*"`, the length of the stop, and your name.
3. When the hub is back, let the silence expire on the same page. Close the port-forward.

## Test it once

At a time that you choose, without a silence: `make uninstall-hub-heartbeat` on the hub, and wait 40
minutes. The e-mail comes after about 20 minutes, the text message after about 35. Then run
`make install-hub-heartbeat`; the report ends by itself.

## Limits

- “Alive” means the hub can send to Pushgateway. It does not mean the hub is secure: any program on
  the hub that can reach `127.0.0.1:9091` can send either signal.
- A broken link to Hostinger looks like a dead hub. The watch cannot distinguish those cases.
- If Hostinger and the hub are both down, no alert is sent. If their shared mail account is blocked,
  neither e-mail nor text can arrive.
- A mail account that refuses mail is noticed at the next message that Alertmanager tries to send, not
  before. After a refusal the sign "alerts work" stops until a later message gets through. If nothing
  has to be sent for a long time, `HubAlertsNotDelivered` stays although the account works again.
- After a first report, a second one of the same kind can come late: up to 2 hours for the text
  message and up to 6 hours for the e-mail (`group_interval`).
- The Hostinger Pushgateway is a ClusterIP service. Its hub port-forward must remain bound to
  `127.0.0.1`; do not expose the receiver outside the cluster and hub.
