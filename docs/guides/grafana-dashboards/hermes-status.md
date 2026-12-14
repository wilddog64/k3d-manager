# Hermes Status (`hermes-status`)

[← Grafana dashboards index](../grafana-dashboards.md)

Eight panels, the first six from `hermes_*`:

| Panel | Query |
|---|---|
| Active incident | `sum(hermes_incident_active) or vector(0)` |
| Minutes since last poll | `max((time() - hermes_last_poll_timestamp_seconds) / 60)` |
| Degraded sensors | `count(hermes_sensor_status{status="degraded"}) or vector(0)` |
| Unknown sensors | `count(hermes_sensor_status{status="unknown"}) or vector(0)` |
| Current Hermes findings | `hermes_sensor_status` |
| Sensor status history | `hermes_sensor_status` over time |
| What each public site answers | `max by (host, answer) (k3dm_public_endpoint_answer)` |
| Minutes since the last public check | `max((time() - k3dm_public_endpoint_last_check_timestamp_seconds) / 60)` |

Hermes runs **off-hub** as a macOS LaunchAgent (`com.k3d-manager.hermes`) and publishes a
redacted snapshot — no tokens, no raw log lines — as a `platform-ops` ConfigMap.
`K3DM_HERMES_PUBLISH_STATUS=0` disables publication, and the dashboard then ages out via
*Minutes since last poll* rather than going blank, which is the point of that panel.

Read *Minutes since last poll* **first**. A stale poll age invalidates every other panel on
the dashboard: sensor states are a snapshot, not a live read. Two sensors reading `unknown`
together (`eso` + `data_layer`) is the webhook-down signature and pages by SMS,
bypassing the correlator — see `docs/guides/hermes.md`.

The public-site panels come from Hermes' own check, pushed after each poll. A site that only asks for a login is grey,
because the service behind the login is not proven. An unreadable check sends nothing, so *Minutes since the last
public check* grows instead of the table turning green. The seven answers are explained in
[public endpoint alerts](../../howto/public-endpoint-alerts.md).
