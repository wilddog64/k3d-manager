# Private monitoring overlay: the public half

**Status:** LANDED — `7bb17417` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; Claude finished the tests and split the loader; 12 of 12 planted errors caught); live on the hub since 2026-12-29 (deployed and loaded by the operator, `055df245`): marker present, all private targets measured, its alerts inactive. A test alert (severity critical, named TEST, operator's yes) went through Alertmanager and reached the operator the same day
**Parent:** security track ([`docs/security/zero-trust.md`](../security/zero-trust.md)), no release slot; lands on `k3d-manager-v1.52.1`
**Asked by:** operator, 2026-12-29; designed by the security agent and Claude
**Intent approval words:** operator, 2026-12-29, directly in the session of the security agent: "approved"
**Intent approved:** operator, 2026-12-29
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude, then the security agent
**Risk:** low: a new blackbox module, one warning rule, one step that does nothing without a folder

## Why

Some probes of our own machines name addresses and ports that do not belong in a public repository. They live in a private repository that the hub clones. This spec is the generic public half: how the hub loads such a folder, and how we notice when it is not loaded. **Nothing here names a machine, an address or a port of ours. If the worker finds such a value, it does not write it down.**

## Facts (2026-12-29, read only)

- The hub's Prometheus takes `Probe` and `PrometheusRule` objects with the label `release: kube-prometheus-stack`, from every namespace.
- `scripts/etc/prometheus/rules/public-endpoints.yaml` watches every job whose name contains `blackbox`: `PublicEndpointDown` (value 0), `CloudflareTunnelDown` (sum 0), `PublicEndpointProbeAbsent`. A private probe with such a name, for a port that must be closed, would be a false critical alert, and would hide the other two.
- Files in `scripts/etc/prometheus/rules/` reach the hub through Argo CD (`prometheus-rules-hub`) after a hub deploy.
- `yq` (mikefarah, v4) and `jq` are on every machine (`scripts/etc/machine/brew.*.list`).

## Build

1. **Module** `tcp_connect` in `scripts/etc/helm/observability/blackbox-exporter-values.yaml`: `prober: tcp`, `timeout: 5s`, `tcp: { preferred_ip_protocol: ip4 }`.
2. **Rule file** `scripts/etc/prometheus/rules/private-overlay.yaml` (form: `alert-delivery.yaml`): alert `PrivateOverlayNotLoaded`, `absent(k3dm_private_overlay_loaded)`, `for: 15m`, labels `severity: warning`, `cluster: hub`. Summary: the private monitoring part of the hub is not loaded. Description: what it watches is unknown now, not safe; run `make private-overlay` on the hub.
3. **Function** `observability_apply_private_overlay` in `scripts/plugins/observability.sh`:
   - Folder: `${K3DM_PRIVATE_OVERLAY_DIR:-$HOME/.local/share/k3d-manager/overlay}/monitoring`. Files: `*.yaml` directly in it, in order of name.
   - No folder, or no such file: prints `no private overlay`, returns 0, calls nothing.
   - **Checks all files before it applies any.** Each file becomes JSON in memory (`yq`), and `jq` accepts it only when it has at least one document and each one is: `apiVersion: monitoring.coreos.com/v1`; kind `Probe` or `PrometheusRule`; `metadata.namespace` exactly `monitoring`; label `release: kube-prometheus-stack`; a `metadata.name`; and for a `Probe` a `spec.jobName` that is there and does not contain `blackbox`. A link or a file that is not a normal file is refused.
   - One refused file: prints its name and the reason in fixed words (`not YAML`, `empty`, `kind not allowed`, `wrong namespace`, `label missing`, `name missing`, `job name not allowed`, `not a normal file`), applies nothing, returns 1. The reason never holds a value from the file.
   - Applies **the JSON that was checked**, not the file again, by standard input, with the hub's context `k3d-k3d-cluster`. Prints for each file `NAME applied` or `NAME failed`. The output and the error text of `yq`, `jq` and `kubectl` are never shown: they can quote content. One failure: the others are still tried, the function returns 1.
   - Shell tracing (`set -x`) must not print content: put it off inside the function and set it back as it was.
4. `deploy_observability` calls it after its rules. A failure is a warning there and does not stop the bring-up.
5. `make private-overlay` calls the function. `make help` shows it as its neighbours.
6. **Docs:** `docs/security/private-monitoring-overlay.md`: what it is, the folder, the marker, the job name rule and why, that an object taken out of the folder stays on the cluster until it is deleted by hand, and this sentence: a firewall of a provider that we do not manage is watched from outside, and an alert comes when something that must be closed can be reached. One row in the table of `docs/security/zero-trust.md`. CHANGELOG under `[Unreleased]`.

## Tests, with these names

`scripts/tests/bin/test_private_overlay_rule.py` (form: `test_alert_delivery_rule.py`, real `promtool`):
- `test_missing_marker_fires_after_fifteen_minutes` (silent at 14m, fires at 16m)
- `test_present_marker_is_quiet`
- `test_example_overlay`: an example of a private part, written in the test, with the documentation address `192.0.2.10`, ports `1111` to `1116` that must be closed and `1117` as the control, job `private-port-example`. Rules: exposed = `max_over_time(probe_success{...must be closed...}[10m]) == 1`; unknown = the same `== 0` for the control; incomplete = `(count(max_over_time(probe_success{...}[10m])) or vector(0)) < 7`; marker = `vector(1)`. Cases: a) one open, control open: exposed; b) one open, control closed: exposed and unknown; c) all closed, control open: nothing; d) all closed, control closed: unknown only; e) one open for a single sample: exposed; f) six of seven series: incomplete; g) no marker: not loaded; h) marker, no series: incomplete.
- `test_public_endpoint_rules_ignore_the_example`: the real `public-endpoints.yaml` over case c with healthy public probes: nothing fires. Control in the same test: with the job name `blackbox-example`, `PublicEndpointDown` fires.

`scripts/tests/plugins/observability_private_overlay.bats` (stub `_kubectl` that stores its arguments and standard input; real `yq` and `jq`; a folder of the test; never the real home):
- `no folder and an empty folder are not an error`
- `good files are applied in order, to the hub context`
- `one bad file stops all of them` (each reason above, one case each, the bad file sorted last; the stub was never called)
- `no content is ever printed` (a secret word in a good, a refused, a broken file and in the error text of the stub; also under `set -x`; control: the word did reach the standard input of the stub)
- `a failed apply is said and the others are tried`
- `the bring-up goes on after a refused overlay`
- `what was checked is what is applied` (the file changes after the check)

`scripts/tests/plugins/observability_public_endpoint_probes.bats`: `the tcp module is there`.

## Files

| File | Change |
|---|---|
| `scripts/etc/helm/observability/blackbox-exporter-values.yaml` | 1 |
| `scripts/etc/prometheus/rules/private-overlay.yaml` | 2, new |
| `scripts/plugins/observability.sh` | 3, 4 |
| `Makefile` | 5 |
| `docs/security/private-monitoring-overlay.md` | 6, new |
| `docs/security/zero-trust.md` | 6 |
| `CHANGELOG.md` | 6 |
| `docs/api/functions.md` | 3, one row, only if the neighbours have one |
| `scripts/tests/bin/test_private_overlay_rule.py` | tests, new |
| `scripts/tests/plugins/observability_private_overlay.bats` | tests, new |
| `scripts/tests/plugins/observability_public_endpoint_probes.bats` | test |

## Contract readers

- `k3dm_private_overlay_loaded` (new): writer: a recording rule in the private part; reader: `private-overlay.yaml`.
- `tcp_connect` (new): reader: the probe in the private part.
- `K3DM_PRIVATE_OVERLAY_DIR` (new): reader: the function in 3 only.
- `probe_success`: readers `public-endpoints.yaml:23,32,41`; unchanged, kept apart by the job name.

## Acceptance

```yaml
must:
  - the hub loads the probes and rules of a private folder with one command and at the bring-up
  - a hub without its private part is noticed after 15 minutes
must_not:
  - content of a private file is printed, also in an error or a trace
  - an object other than a Probe or a PrometheusRule in the namespace monitoring is applied from the folder
  - a missing or refused folder stops the bring-up
  - an address, a port or the name of a machine of ours is in the public repository because of this
  - a private probe fires or hides an alert of the public pages
evidence:
  - id: PO-E1
    kind: offline
    proves: all must and must_not, by the tests above
    intent: We are told when a port that must be closed can be reached, and when the monitor itself is blind or not loaded. Nothing private is printed or committed.
  - id: PO-E2
    kind: live
    proves: the hub loads the private part and the marker is there
    intent: On the hub the probe runs, the control answers, what must be closed is closed. It needs the operator's own yes first.
interface:
  - make private-overlay
```

## Rules

- Write each test first, with the name above, and see it fail. **A build without all of these tests is not finished and is sent back.**
- Bash 3.2 and bash 5 both: no associative arrays, no `mapfile`; in bats every check that is not the last line ends with `|| return 1`.
- Quote every expansion, no `eval`, `set -euo pipefail` stays as it is in the file. No comments in shell blocks that repeat the code.
- No connection to a cluster, no `kubectl` against a real context, nothing outside of the worktree. Do not commit, push or merge. Change only the files above; if another one is needed, stop and say which.
- Before you end: `shellcheck -S warning scripts/plugins/observability.sh`, both bats files under bash 5 and `/bin/bash`, `python3 -m pytest` of the new file, `make check-doc-links`.
- Last message: each number of Build, and each test by its name, done or not done, and the files you changed.
