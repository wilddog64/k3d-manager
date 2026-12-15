# Hermes incident evidence capture
<!-- covers: bin/k3dm-hermes scripts/lib/hermes/incident_*.py -->

Hermes can keep a small, private snapshot of read-only facts when the public reachability check
first reports `single-service` or `edge-down`. It includes that reading, the tunnel launchd state,
connector readiness, and summaries of three local logs. The default directory is
`~/.k3dm/hermes/incidents/`; each capture contains `bundle.json` and `report.md` with private file
modes. The budget is three captures per incident, at least 900 seconds apart. A failed capture
attempt uses one slot in that incident's budget. The 3600 second cooldown starts from the first
healthy reading. Retention keeps at most 20 captures from the last 14 days. A pruning problem is
recorded as `prune_warning` in state.

Capture happens in the same poll immediately after the reachability reading and before other
sensors or repair proposals. It records when that reading completed, not when the outage began.
There is no upper bound on delay: the index refresh runs before the poll cycle and can take many
minutes, and a slow probe adds more delay. A single transient failing reading can trigger a
capture before the sensor's debounce. A probe that gives no result reads `unknown` and triggers
no capture.

Run `bin/k3dm-hermes incident-capture` to save one capture on demand. It performs the existing
public probe and the same read-only evidence collection, without changing Hermes state. Automatic
capture can be disabled with `K3DM_HERMES_INCIDENT_CAPTURE_ENABLED=0`.

Read `report.md` for the trigger, each source's collection result, the likely causes, and the
checks marked not checked. Schema 2 adds whether each failing site's local service answers from the
hub, whether the app cluster API answers, and the number of deployments that are not ready. The
cause list uses fixed rules: `check_missing` means the public check could not be read;
`tunnel_or_edge` means failing public sites still answer locally; `service_behind` means their local
services do not answer; `app_cluster_unreachable` means the app API could not be reached from the
hub; and `app_not_ready` means one or more deployments are not ready. These describe observed facts,
not a proven cause. “Not checked” names a source that was unavailable, timed out, or errored.
Schema 1 capture folders have no causes. Capturing these additional facts can take about 13 seconds
longer, or 21 seconds when every command must be killed. `bundle.json` contains structured facts
and match counts, not log lines. Zero matches means none of the nine known
phrases appeared in the scanned log bytes; it does not mean the log had no errors. The default
logs are the cloudflared log under the provider state directory, `/tmp/k3d-manager-tunnel.err`,
and `/tmp/k3d-manager-tunnel-vault.err`. Override them with `K3DM_HERMES_CAPTURE_TUNNEL_LOG`,
`K3DM_HERMES_CAPTURE_SSH_LOG`, and `K3DM_HERMES_CAPTURE_SSH_VAULT_LOG`. Set
`K3DM_HERMES_INCIDENT_DIR` to change the capture root.

Capture is read-only apart from writing its private evidence folder. Schema 3 also keeps
what each public site answered and how many redirects it made, names redirect loops in the report, and adds
two causes: `redirect_loop` means a public site redirects without end, and `login_only` means a site
only asked for a login, so the service behind it is not proven. Schema 2 bundles remain readable.
