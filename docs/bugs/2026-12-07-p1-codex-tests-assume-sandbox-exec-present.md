# P1 codex /ask tests fail on Linux CI: they assume `/usr/bin/sandbox-exec` exists

**Status:** LANDED — 26442d17 (2026-12-07); CI on the pushed head pending
**Priority:** P1 (blocks CI on `k3d-manager-v1.49.0`, so blocks the promote)
**Introduced by:** 73614c69 (v1.49.0 P1)
**Should have been caught by:** offline test (one pytest run on Linux; Claude's runs were all on macOS, where the binary exists)
**Introducing change reviewed:** yes (Neon)
**Waiting on:** scheduled run — since 2026-12-07 (CI on the pushed head)
**Prior art:** none above threshold — identifier pass on `sandbox-exec` + `test-python` finds only the P1 spec; similarity pass not run (m4)
**Approval:** operator, 2026-12-07 — enabling work for P1 (no release slot); test files only.
**Intent approved:** operator, 2026-12-07
**Intent approval words:** operator, 2026-12-07: "Approve, dispatch (Recommended)"

## What happened

CI run 47933633105 on `216bfcb1` (2026-12-07): `test-python` failed, 10 failed / 3813 passed, all in
`scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py`. These tests patch `agent._ask_os_sandbox_enabled` to `True`
but not the `os.access("/usr/bin/sandbox-exec", os.X_OK)` check in `_run_cluster_ask`. The Ubuntu runner has no
`/usr/bin/sandbox-exec`, so production correctly refuses ("❌ /ask could not sandbox codex, so it did not run.") and the
tests that expect a spawn fail. The one test that also patches `os.access` (`:219-228`) passes on CI. Production code is
correct; only the tests are not portable.

Failing: `test_cleanup_error_still_releases_semaphore`, `test_codex_cleanup_survives_locked_folders`,
`test_codex_kube_cache_is_per_run`, `test_codex_run_folder_is_outside_job_dir`, `test_codex_runs_with_a_job_scoped_home`,
`test_codex_spawn_output_never_follows_links[regular|file-link|dir-link|fifo]`, `test_unsafe_codex_home_fails_ask_closed`.

## Before You Start

- `git pull` on `k3d-manager-v1.49.0`; read this doc and the test file in full before editing.
- Do not read or change production code.

## Change

In `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py` only:

1. Add near the top (after the imports and fixtures):

```python
def _sandbox_on(monkeypatch, agent, present=True):
    monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: True)
    original_access = agent.os.access
    monkeypatch.setattr(
        agent.os, 'access',
        lambda path, mode, *a, **k: present if str(path) == '/usr/bin/sandbox-exec' else original_access(path, mode, *a, **k))
```

2. Replace every `monkeypatch.setattr(agent, '_ask_os_sandbox_enabled', lambda: True)` (and the double-quoted form, with
   its `original_access`/`os.access` lines at `:219-226`) with `_sandbox_on(monkeypatch, agent)`. Leave the `lambda: False`
   lines and the real-sandbox tests (`*_for_real`, which skip without the binary) as they are.
3. Add `test_codex_refuses_when_sandbox_exec_is_missing` (positive control for the stub): `_sandbox_on(monkeypatch, agent,
   present=False)` with the usual spawn recorder; a codex ask posts `could not sandbox codex`, the recorder is never
   called, and no `codex-runs/<job>` folder remains.

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py` | helper, call-site swap, one new test |

## Rules

- Test file only; no production change. LF endings. `make lint-python` clean.
- Run the file on macOS (`env -i HOME="$HOME" PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin`) and report.

## What NOT to Do

- Do NOT change production code, other test files, `memory-bank/`, or create a PR; do NOT skip hooks.
- Do NOT skip or `xfail` any test to make it pass on Linux.

## Definition of Done

- [ ] All tests in the file pass on macOS; the new test passes.
- [ ] Report the changed call sites by line. Leave the change uncommitted; Claude commits as
      `test(ask): stub sandbox-exec presence so codex tests run on Linux CI` and verifies on Linux (Docker).

## Acceptance

```yaml
must:
  - id: M1
    text: Every codex spawn test in the file passes on Linux without /usr/bin/sandbox-exec and still passes on macOS.
must_not:
  - id: N1
    text: A test reaches a codex spawn on a host without sandbox-exec only because the stub hides a missing binary when present=False is requested.   # mutant - helper ignores present (always True): test_codex_refuses_when_sandbox_exec_is_missing goes red
  - id: N2
    text: Any of the 10 CI-failing tests still fails on Linux.   # red on 73614c69 under python:3.12 Linux (Docker)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1, N2]
    intent: "Shows that the codex /ask tests now pass on CI's Linux machines as well as on the Mac, so the release branch goes green and can be promoted, while a test still proves /ask refuses codex when the sandbox tool is missing."
interface:
  - scripts/tests/bin/test_webhook_ask_readonly_kubeconfig.py (_sandbox_on)
```
