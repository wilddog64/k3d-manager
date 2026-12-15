# Bug: Hermes alert_delivery reports UNKNOWN with no diagnostic reason

**Filed:** 2026-10-13, operator screenshot
**Branch:** `k3d-manager-v1.46.1`
**Status:** VERIFIED — fixed by `aa1196ed` (v1.43.15)
**Priority:** P2 — alert delivery monitoring unavailable; manual read-only probe is a workaround
**Classified:** P2 by gemini-4-argon-medium, 2026-11-12 (The `alert_delivery` health sensor is degraded (`unknown` status with masked probe errors due to missing `PyYAML` in launchd `PATH` and broad exception handling), while actual alert delivery is unaffected and operator…); Claude proposed P2. Agreed.
**Triage:** carry → v1.46.0 — grooming 2026-11-22, operator; was: passed over, 1st — grooming 2026-11-12, operator.
**Re-triage:** 2026-11-27 — move → v1.46.1 patch (unrelated to the v1.46.0 goal; operator 2026-11-27)
**Release:** v1.46.0 (bug fix carried per docs/roadmap.md) (backlog triage, Claude, 2026-10-22)
**Severity:** Medium — blind spot in monitoring the alert delivery path; **not evidence of an actual alert blackout**
**Component:** `scripts/lib/hermes/sensors.py` (`alert_delivery`); `bin/k3dm-alert-delivery-status`; Hermes dashboard
**Related:** `docs/bugs/2026-09-23-hostinger-alertmanager-discards-every-alert.md`

## Symptom

The Hermes sensor table shows `alert_delivery` with status `unknown`, evidence `alert delivery probe unavailable`, frequency `hour`, source `hermes`. The screenshot does not identify the cause or establish whether Alertmanager is successfully delivering notifications.

Source inspection on `k3d-manager-v1.43.2` confirms `alert_delivery()` runs `bin/k3dm-alert-delivery-status --json` and treats non-zero exit, empty/invalid JSON, `available=false`, or empty/malformed cluster data as errors. Its broad `except Exception` returns the same uninformative evidence for **every** failure, discarding exit status and reason. The Bash probe also emits `{"available":false}` for kubectl/Secret errors and may hide stderr from kubectl. No live command was executed from this cloud session.

## First diagnostic (read-only; operator/local Claude)

1. From the same host/environment where Hermes runs, execute `bin/k3dm-alert-delivery-status --json`; **capture exit status and redacted stderr**. Do not dump raw generated Alertmanager Secret or credentials.
2. Check `kubectl config get-contexts -o name`, hub/app context accessibility and RBAC for `monitoring` Alertmanager CR and generated Secret. The script skips unavailable configured contexts but returns failure if a present context's API/Secret read fails.
3. Verify `python3` and PyYAML are available in the Hermes launchd execution environment. The probe invokes `import yaml` inside a subprocess; `ModuleNotFoundError` would be collapsed to `unknown`.
4. Inspect the generated Alertmanager Secret's **metadata/keys only**, and verify the gzip configuration parsing path without printing secret values.
5. Distinguish a temporarily unreachable cluster, missing generated config, missing dependency, parsing error, and unexpected probe payload. Correlate with launchd logs and prior known-live alerts before classifying delivery itself as broken.

## Required behavior

- Sensor retains `unknown` when probe fails, but emits a **bounded, redacted reason code** (e.g. `probe_exit_nonzero`, `probe_invalid_json`, `probe_missing_clusters`, `probe_dependency_missing`, `cluster_query_failed`) and safe truncated diagnostic detail in local logs. Do not log Secret contents, tokens, generated Alertmanager configuration, or unbounded stderr.
- Probe reports an explicit, machine-readable error reason and affected *context* when possible; partial/inaccessible coverage is not falsely reported as all healthy.
- Sensor and dashboard differentiate `unknown` (can't check) from `degraded` (actual delivery blackout detected), and retain enough evidence to troubleshoot without SSH guesswork.
- Preserve current read-only access and existing alert routing behavior; do not auto-reconfigure Alertmanager.

## Verification

- Reproduce the current failure with the actual probe on the Hermes host and record sanitized reason and exit code; update this bug with observed cause.
- Test real probe parsing using fixture CR/Secret data, with stubbed `kubectl` and missing `yaml` dependency; do not merely stub the `run` callback of the sensor, which previously allowed a probe defect to pass green (documented in `docs/plans/v1.40.0-slack-corpus-qa.md`).
- Verify sensor produces `unknown` with actionable, sanitized reason for each probe failure, `healthy` for valid deliverable route(s), and `degraded` only for a proven null-sink/missing-config blackout.
- Confirm the dashboard displays the reason and returns to healthy/degraded after the underlying condition is corrected.

## What NOT to do

- Do not treat `unknown` as evidence of a real alert outage.
- Do not print or publish the contents of Alertmanager generated Secrets.
- Do not modify alert rules, delivery routes, Kubernetes resources or operator credentials as part of diagnosis.
- No destructive recovery, cluster restart or bypass of Hermes read-only policies.

## Scheduling

Bug doc only; assign a repair release in regular triage. No implementation changes were made.

## Consolidated 2026-10-15 (operator-approved merge)

Two later docs reported the same `alert_delivery` → `unknown` symptom and are now marked DUPLICATE of
this one. Their extra evidence and scope carry over here:

- `2026-10-13-hermes-alert-delivery-unknown-no-diagnostics.md`: the operator ran
  `bin/k3dm-alert-delivery-status --json` by hand on the M4 while Hermes showed `unknown`. It exited 0,
  `available=true`, two clusters (`k3d-k3d-cluster` 6 child routes, `ubuntu-hostinger` 5), both with a
  null root receiver. So the probe can succeed by hand while the Hermes poll fails. Compare the
  launchd environment (PATH, python3, PyYAML, kubeconfig) with the interactive shell. The sensor's
  blanket `except Exception:` is what hides the cause.
- `2026-10-15-hermes-alert-delivery-unknown-masks-probe-errors.md`: seen after an ACG sandbox bring-up
  and teardown. The probe picks contexts by **kubeconfig presence**, not by whether the cluster
  is live, so a torn-down sandbox's leftover context is a likely trigger. Required: per-context
  status (`healthy`, `degraded`, `skipped_expected_offline`, `unknown`), one dead context must not fail
  the whole probe, a required cluster with no evidence stays `unknown`, and docs must say this checks
  routing configuration, not real email/Slack delivery. Tests: an offline sandbox, an unreachable
  persistent cluster, a missing Secret, invalid JSON, no clusters, partial success, and a real
  null-route blackout.

## Recurrence 2026-11-06: root cause on the M5

`alert_delivery unknown / alert delivery probe unavailable` in every Hermes record since 2026-10-31T01:49:11Z. Run by hand on the M5:

    bin/k3dm-alert-delivery-status --json
    rc 1
    {"available":false}
    ModuleNotFoundError: No module named 'yaml'

The script's route-shape step (`bin/k3dm-alert-delivery-status:50`) does `import yaml` under `python3`, Homebrew 3.15 on the M5, which has no PyYAML. Machine setup does not provide it, and the sensor's bare `except` hides the reason, as this bug said. Fix should drop the dependency or provide it through machine setup, and surface the stderr line. Live check: the Hermes record shows `alert_delivery healthy`.

## Cause confirmed on the M5 (m5-air.local, 2026-11-08, operator-run)

- Run with Hermes's plist `PATH` and nothing else: `env -i HOME="$HOME" PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin bin/k3dm-alert-delivery-status --json` printed `ModuleNotFoundError: No module named 'yaml'`, then `{"available":false}`, rc 1.
- The installed plist's `PATH` is that value (`plutil -extract`, rc 0). `/opt/homebrew/bin/python3` and `/usr/bin/python3` both fail `import yaml`. `/opt/homebrew/bin/bash` exists.
- A hand run inside the repo fails the same way, but through the direnv Python 3.15 environment, which is a different interpreter.
- Ruled out: `mapfile: command not found` (rc 127) came once, from an `env -i` command that built its variables with a zsh expansion. The literal-`PATH` run got past line 8, so it was most likely that command's fault, not Hermes's.
- Not established: why October's M4 failed. This cause is proven on the M5 only.
- `bin/k3dm-machine-setup:109,264` installs PyYAML only into a virtualenv this probe does not use. Homebrew has no `pyyaml` formula. Fix specced in `docs/bugs/2026-11-08-hermes-alert-delivery-probe-uses-python-without-pyyaml.md`: the probe puts that virtualenv first on its own PATH.
- Not an observed delivery failure: the probe never reached its route check, so delivery is unknown, not broken.
- The reason-code work under Required behavior is still open and separate.

## Check — 2026-12-13 (Claude, read-only)

The probe puts the k3d-manager venv, which has PyYAML, first in `PATH` (`bin/k3dm-alert-delivery-status:5-8`). Live: the Hermes cycle on the M5 at
20:53Z today reported all 16 checks healthy, `alert_delivery` included.
