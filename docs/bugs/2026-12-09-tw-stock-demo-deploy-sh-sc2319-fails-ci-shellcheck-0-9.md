# tw-stock-demo: deploy.sh restore trap fails CI shellcheck 0.9.0 (SC2319); local shellcheck 0.12.0 passes

**Status:** VERIFIED — tw-stock-demo@3e06a0b5 (offline_tested 2026-12-09; CI shellcheck 0.9.0 test passed on 3e06a0b). Was: OPEN — captured 2026-12-09 by Claude from tw-stock-demo CI on `v0.0.21` head `fdf63aa`
**Priority:** P2
**Introduced by:** tw-stock-demo@fdf63aa3 (`tsd-v0021b-demo-host-undo`)
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Neon)
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "Approved" (E1 as worded)
**Prior art:** exact-slug glob `*shellcheck*`, `*sc2319*` and a text search of `docs/bugs`/`docs/issues` for shellcheck-version issues: no match; `make find-similar-docs` not run (embeddings credential unavailable in this session)
**Project / branch:** tw-stock-demo, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`

## Symptom

tw-stock-demo CI `test-all` on `fdf63aa` (ubuntu-24.04, apt shellcheck 0.9.0): `1 failed, 97 passed, 3 skipped`.
`test_demo_host_scripts_pass_shellcheck` fails:

```
In deploy/demo-host/deploy.sh line 129:
  local saved=$?; trap - EXIT
              ^-- SC2319 (warning): This $? refers to a condition, not a command.
```

The previous head `99795c9` was green. Locally (m4, shellcheck 0.12.0) the same file passes, so the verification
gate and the land run were green.

## Root cause

- `restore_recover` is the real-restore EXIT trap handler; `$?` as its first statement is the script's exit status,
  which is correct at runtime. shellcheck 0.9.0 reports SC2319 for it anyway, and 0.12.0 does not. Checked: the
  warning stays when the function is moved to top level unchanged, so it is how 0.9.0 reads `$?` at a function's start.
- The gate ran a different shellcheck version than CI. The tests call whatever `shellcheck` is on PATH.

## Proofs

| # | Fact | Evidence |
|---|---|---|
| P1 | 0.9.0 flags line 129 of the landed file; 0.12.0 does not | Claude, m4, 2026-12-09: `koalaman/shellcheck:v0.9.0` (digest `sha256:f35e8987…446a45`) → SC2319 at 129; local 0.12.0 → rc 0 |
| P2 | The fix below is clean under both versions and keeps the exit status | same: patched file → 0.9.0 rc 0, 0.12.0 rc 0; `bash -c` model of the trap pattern with `(exit 3)` → trap sees 3, script exits 3 |
| P3 | The fix keeps the existing tests green | scratch worktree at `origin/v0.0.21` + patched `deploy.sh`: `tests/test_demo_host.py` 38 passed |

## Fix

`deploy/demo-host/deploy.sh` only, four lines (the restore trap reads the status from a variable set in the trap
string, never `$?` inside the function):

- top-level state: add `restore_status=0` beside `restore_patch=0`;
- `restore_recover`: `local saved=$?;` → `local saved=$restore_status;`;
- `trap restore_recover EXIT` → `trap 'restore_status=$?; restore_recover' EXIT`;
- success path: `then restore_recover; fi` → `then restore_status=0; restore_recover; fi`.

No other change. No `# shellcheck disable` comment.

## What NOT to do

- Do not add `shellcheck disable` directives or change the test's shellcheck severity.
- Do not change any other behaviour of `deploy.sh`, the tests' stubs, or CI configuration in this fix.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/deploy.sh` | the four lines above |
| `tests/test_demo_host.py` | `test_real_restore_guarded_and_recovers`: add a case that a failing restore Job makes `deploy.sh restore … --to stockdemo` exit with a non-zero status (the trap passes the status through) |

## Tests

1. `test_real_restore_guarded_and_recovers` (extended): with the restore Job stub reporting Failed, `deploy.sh` exits
   non-zero **and** Grafana and both CronJobs are put back. Mutant: trap string `trap 'restore_status=0; restore_recover' EXIT`
   (status lost → exits 0).
2. `test_demo_host_scripts_pass_shellcheck` (existing): passes under shellcheck 0.9.0 and 0.12.0.

## Acceptance

```yaml
must:
  - id: M1
    text: deploy/demo-host/deploy.sh passes shellcheck -S warning under both 0.9.0 (CI) and 0.12.0 (local)
must_not:
  - id: N1
    text: a failed real restore exits 0, or leaves Grafana or the CronJobs changed
    red_on_prefix: no (pre-fix already passes the status through; N1 guards the new trap string)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: by Claude - shellcheck -S warning on both scripts with koalaman/shellcheck:v0.9.0 and local 0.12.0; env -i pytest tests/test_demo_host.py; the named mutant red; then tw-stock-demo CI test-all green on the pushed head
    intent: "The demo-host scripts pass the same lint check CI uses as well as the newer one here, and a failed restore still reports failure and still switches the dashboard and scheduled jobs back on."
interface:
  - bash deploy/demo-host/deploy.sh restore <dump> --to stockdemo (exit status unchanged)
```

## Prevention (note, not part of this fix)

The verification gate should lint with CI's shellcheck version: run `koalaman/shellcheck:v0.9.0` (pinned by digest)
next to the local one in `/verify-dispatch` for tw-stock-demo, or pin shellcheck in CI to the local version. Captured
here for the next groom.

## Verification

- 2026-12-09 (Claude): diff = the four lines; the existing `test_real_restore_guarded_and_recovers` already kills the
  status-lost mutant, so no test was added. shellcheck 0.9.0 (pinned digest) and 0.12.0 clean; gate green; CI on
  `3e06a0b`: the shellcheck test passed. That CI run failed on a separate pre-existing race:
  `docs/bugs/2026-12-09-tw-stock-demo-test-deploy-order-sigpipe-race.md`.
