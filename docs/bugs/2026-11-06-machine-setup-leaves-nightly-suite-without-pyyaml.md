# Bug: machine-setup leaves the nightly test agent without PyYAML

**Status:** VERIFIED — restated 2026-11-07 by Claude, verification already recorded below; was: LANDED `785f25a4`, VERIFY PASS (independent tests from Acceptance only, rerun by Claude: 5 of 5 on the landed tree; M1, M2, M3 red pre-fix; N1 and N2 red by mutants). Claude tightened Luna's M3 test (it did not prove the venv came first on PATH) and removed a test-only template override. `scripts/tests/bin/machine_setup_acceptance.bats` landed outside `## Files` by allowed exception: its complete-machine fixture needed a complete venv; no assertion changed. A real install of the three pins on Python 3.15.2 passed on the M4; the M5 venv has pytest and ruff and lacks yaml. Live E2 open.
**Priority:** P2
**Severity:** medium. The nightly offline suite on the M5 has been red since the cutover, so `OfflineSuiteFailing`, `OfflineSuiteRunIncomplete` and `OfflineSuiteStale` fire on real and environmental failures alike. The suite cannot warn about a real regression.
**Approval:** operator, 2026-11-06: "go ahead for those two".
**Filed:** 2026-11-06
**Detected by:** Claude, read-only M5 check of `docs/bugs/2026-11-02-hostinger-offline-suite-alerts.md`
**Branch:** `k3d-manager-v1.43.14`
**Related:** `docs/bugs/2026-11-02-hostinger-offline-suite-alerts.md`, `docs/bugs/2026-11-06-webhook-hub-eso-test-breaks-on-python-3-15.md`, `docs/bugs/2026-10-28-offline-test-all-grep-guard-and-e2e-dispatch-regressions.md`

## Problem

Read-only capture from `m5-air`, 2026-11-06 about 17:40Z:

- `com.k3d-manager.test-metrics` runs `make test-all` at 04:30 local with `/Users/cliang/.pyenv/shims:/opt/homebrew/bin:...` as PATH. `python3` resolves to `/opt/homebrew/bin/python3`, 3.15.2, with no PyYAML.
- `~/Library/Logs/k3dm-test-metrics.log` holds 125 `ModuleNotFoundError: No module named 'yaml'` lines.
- The last run reports 29 failed of 1995, `k3dm_test_run_complete 0`, exit code 2. The last passing run is 2026-10-28 22:42Z.

The M4 passes only because its PyYAML was installed by hand into `~/Library/Python/3.15/lib/python/site-packages`. Nothing in `bin/k3dm-machine-setup` provides it: `ensure_python_tools` (`bin/k3dm-machine-setup:187`) installs only `pytest` and `ruff` into `~/.local/share/k3d-manager/venv`, returns early when those are found, and the agent's PATH does not include that venv.

Not every one of the 29 is proven to be this cause. Case 500 is fixed by `2ee593e3`, but the M5 checkout was 30 commits behind. Cases 64 and 332 are not classified. Whatever still fails after this fix gets its own bug.

## Fix

1. `ensure_python_tools` also requires `import yaml` in the venv and installs `PyYAML==6.0.3` there. The early returns must not skip this when `ruff` and `pytest` are already present. In check mode, a venv without PyYAML is reported as missing and nothing is installed.
2. `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl` puts `{{HOME}}/.local/share/k3d-manager/venv/bin` first on PATH.

## Files

- `bin/k3dm-machine-setup`
- `scripts/etc/launchd/com.k3d-manager.test-metrics.plist.tmpl`
- `scripts/tests/bin/machine_setup.bats`

## Acceptance

```yaml
must:
  - id: M1
    text: "In setup mode, with ruff and pytest already available and a venv that cannot import yaml, machine-setup installs PyYAML pinned to 6.0.3 into that venv and reports success."
  - id: M2
    text: "In check mode, a venv that cannot import yaml is reported as a python-tools failure."
  - id: M3
    text: "The rendered test-metrics plist has the k3d-manager venv bin directory as the first PATH entry."
must_not:
  - id: N1
    text: "Check mode installs nothing and does not create or change the venv (paired positive control: M1 shows setup mode does install)."
  - id: N2
    text: "A venv that already imports yaml, ruff and pytest triggers no install."
evidence:
  - {id: E1, proves: [M1, M2, M3, N1, N2], kind: offline, text: "Black-box tests running bin/k3dm-machine-setup with a scratch HOME and XDG_DATA_HOME and a stub python/pip recording its calls, each asserting first that it is pointed at the scratch paths. M1, M2 and M3 red on the pre-fix commit; N1 and N2 red by a mutant."}
  - {id: E2, proves: [M1, M3], kind: live, text: "After the operator updates the M5 checkout and runs make machine-setup ROLE=hub and make install-test-metrics, the next 04:30 run has no 'No module named' line in its log. Remaining failures are listed and filed."}
interface:
  - "bin/k3dm-machine-setup, mode check and mode setup, ensure_python_tools"
  - "make install-test-metrics with K3DM_AGENT_LOAD=0"
```

## Recurrence — 2026-11-28 (Slack-triggered `make test-all` on m5)

Read-only, Claude, m5-air 2026-11-28. Slack job `0f383153` (`make test-all`, started 2026-11-27 18:28): Python 3007
passed; `[k3dm-test-metrics] 7001 cases, 92 failed`; `make: *** [test-all] Error 2`. Previous hub test-all job
`16aadbe5` also failed (rc 124) with the same messages. 55 of 92 BATS failures print `no python3 with PyYAML found
(tried: /opt/homebrew/bin/python3, … /usr/bin/python3); set K3DM_TEST_PYTHON3` (e.g.
`scripts/tests/lib/ci_workflow_no_stage2.bats:34`). The venvs now have it (`~/.local/share/k3d-manager/venv` and
`pytest-venv`: PyYAML 6.0.3), but the webhook job's PATH does not include them, so the BATS helper only tries the
Homebrew 3.15.2 and system 3.9.6 interpreters, neither of which has `yaml`. So this fix covered the launchd
test-metrics agent, not the webhook `make test-all` path. Remaining 37 failures (17 `hub snapshot:` cases 1700–1732,
371, 2152–2153, 24 and others) not yet read; they may be the same environment or real. The m5 working checkout is
`k3d-manager-v1.46.0` at `d5c16fb08` (behind origin by 282); which tree the webhook job ran is not confirmed.
**Waiting on:** operator decision — since 2026-11-06 (export `K3DM_TEST_PYTHON3` to the venv python in the webhook job env, or put the venv first on its PATH; then rerun and read the 37)
