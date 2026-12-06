# Hub host status

Run `make host-status` or `bin/k3dm-host-status --check` on the hub. The command is read-only and reports Hermes, webhook, cloud bridge and Cloudflare tunnel facts. It requires `${XDG_CONFIG_HOME:-$HOME/.config}/k3d-manager/machine-role` to contain `hub`.

The webhook probe allows 15 seconds because the health route checks six backends live, each with an 8-second HTTP timeout.

| State | Meaning | Next step |
|---|---|---|
| `healthy` | The service's relevant heartbeat or health probe passed. Hermes may be between scheduled cycles while its marker is fresh. | No action. |
| `degraded` | Webhook answered, but a dependency reports unhealthy. | Review `make webhook-doctor` and the dependency details there. |
| `down` | The launchd service is not loaded or running, or its heartbeat/probe failed. | Review `make webhook-doctor` and the service logs. |
| `connector_down` | cloudflared answered `/ready` with zero ready connections. | Check the Cloudflare tunnel and dashboard. |
| `origin_down` | The connector is ready while the local webhook health probe failed. | Check the webhook with `make webhook-doctor`. |
| `unknown` | launchd or a probe could not provide valid facts, or the webhook credential is unavailable. | Restore the local probe/credential and rerun the check. |

Exit codes: `0` means all four services are healthy; `1` means at least one is degraded or down; `2` means unknown is the only issue; `3` means invalid arguments, an unavailable/non-hub role, or an unwritable JSON destination. `--json PATH` writes the same sanitized status as JSON. No raw launchctl or lsof output is retained.
