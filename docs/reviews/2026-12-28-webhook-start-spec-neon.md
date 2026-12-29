# Neon on the spec "`--help` starts nothing, and a timed-out job always ends" (rev 1)

2026-12-28, blind, `gemini-4-neon-medium`, `a8a9ff06`. Links taken out. All ten points are worked into rev 2.

Reviewed [v1.52.0-batch-webhook-start-and-waits.md] against [bin/k3dm-webhook], [bin/k3dm-vectordb-metrics], [proc.py], [lifecycle.py], and their callers/tests (host verified: `m4-air.local`).

### Findings

1. **BLOCKER** — [bin/k3dm-vectordb-metrics], [test_vectordb_bug_metrics.py] (Q5: Readers)
   - **What goes wrong:** Change 6 changes `main()` to `main(argv=None)` with `argparse`. Existing test `test_vectordb_bug_metrics.py:2386` calls `metrics.main()` with no arguments under `pytest`. Passing `argv=None` to `ArgumentParser.parse_args(None)` reads `sys.argv[1:]` (pytest's flags and file paths) and exits with `SystemExit(2)` ("unrecognized arguments"), breaking the existing test suite.
   - **Smallest repair:** Define `def main(argv=()):` and pass `sys.argv[1:]` only in `if __name__ == "__main__": sys.exit(main(sys.argv[1:]))`. Add `scripts/tests/bin/test_vectordb_bug_metrics.py:2386` to Contract readers.

2. **BLOCKER** — [bin/k3dm-webhook], [auth.py], [auth.py] (Q2: Before arguments are read; Q6: Tests)
   - **What goes wrong:** `bin/k3dm-webhook` imports `webhook.auth` at module load time (`:85-92`), before `main(argv)` runs. On import, `auth.py:33` calls `_keychain_secret("k3dm-slack-signing-secret")` and `auth.py:150` calls `_load_slack_role_map()` -> `_keychain_secret("k3dm-slack-role-map")`. Each spawns `security find-generic-password` via `_spawn_capture_text` (10s timeout + temp file each). Thus `bin/k3dm-webhook --help` and `--nonsense` still query the real macOS Keychain twice (up to 20s if locked, risking Test 1's 20s limit) and violate test Keychain isolation unless `SLACK_SIGNING_SECRET` and `K3DM_SLACK_ROLE_MAP` are set. (`bin/k3dm-vectordb-metrics` has no import-time side effects; `config.py:15,35` also calls `int()` on `K3DM_WEBHOOK_PORT` and `K3DM_ASK_MAX_TURNS` at import time.)
   - **Smallest repair:** Parse CLI args (or handle `--help`/unknown args) in `bin/k3dm-webhook` before importing `webhook.auth` (or make `auth.py`'s Keychain reads lazy — noting `auth.py` would need to be added to `Files`), and set `SLACK_SIGNING_SECRET` and `K3DM_SLACK_ROLE_MAP` in Tests 1–3 as defense-in-depth.

3. **BLOCKER** — [proc.py], [v1.52.0-batch-webhook-start-and-waits.md] (Q3: `stop_group` PID reuse)
   - **What goes wrong:** Change 1 keeps `proc.py:66-94`'s order: `killpg(SIGTERM)` -> reap `pid` with `waitpid(WNOHANG)` -> `killpg(SIGKILL)` unconditionally. Once `pid` is reaped (either before `stop_group` is called, as in Test 7, or during `grace` when the child and its descendants exit on `SIGTERM`), `pid` is freed from the process table and can be recycled for an unrelated process group (e.g., another `setsid=True` job in a concurrent thread). Unconditional `os.killpg(pid, SIGTERM/SIGKILL)` after reaping can kill that unrelated group. Test 7 ("A child that was reaped before: no error") stays green with this fault because `ProcessLookupError` is caught.
   - **Smallest repair:** Before signalling, probe with `os.waitpid(pid, os.WNOHANG)` (or `os.waitid(os.P_PID, pid, os.WEXITED | os.WNOHANG | os.WNOWAIT)`); if `ChildProcessError`, return `0` without calling `killpg`. During the `grace` wait, wait without reaping (`os.waitid(..., WEXITED | WNOHANG | WNOWAIT)`) so the zombie stays pinned and the PID cannot be recycled until after `os.killpg(pid, signal.SIGKILL)` and the final `os.waitpid`.

4. **MAJOR** — [bin/k3dm-webhook-doctor], [v1.52.0-batch-webhook-start-and-waits.md] (Q5: Readers; Q1: Start order)
   - **What goes wrong:** Change 5 prints `k3dm-webhook: port 7443 is in use, nothing was changed`. `bin/k3dm-webhook-doctor:146-148` (`_log_facts`) classifies port conflicts as `"bind"` only when a log line contains `"address already in use"` or `"bind"`. The proposed line matches neither (nor `"traceback"`), so `k3dm-webhook-doctor` silently stops reporting `"bind"` errors. The literal `7443` is also wrong whenever `K3DM_WEBHOOK_PORT` is non-default (including Test 2).
   - **Smallest repair:** Format with `{PORT}` and include `"bind"` / `"address already in use"`, e.g. `k3dm-webhook: cannot bind port {PORT} (address already in use), nothing was changed`, and list `bin/k3dm-webhook-doctor:146-148` in Contract readers.

5. **MAJOR** — [bin/k3dm-webhook], [bin/k3dm-webhook], [v1.52.0-batch-webhook-start-and-waits.md] (Q1: Start order)
   - **What goes wrong:** Two defects in Change 5's start order:
     1. `JOB_DIR.mkdir`, `RUN_DIR.mkdir`, `.ask-sandbox` symlink, and `_init_k8s_ctx()` (which writes/unlinks two temp PEM files and logs) all run **before** taking the port, so a port-in-use exit contradicts `"nothing was changed"`.
     2. `ThreadingHTTPServer(("127.0.0.1", PORT), _Handler)` calls both `bind()` and `listen()` before `_clear_stale_jobs()`. `_clear_stale_jobs()` calls `_lost_notice()` -> `_notify_job()` (up to 10s Slack HTTP timeouts per stale job), so requests arriving between taking the port and `serve_forever()` complete TCP connect into the listen backlog and stall until `_clear_stale_jobs()` finishes.
   - **Smallest repair:** Create `ThreadingHTTPServer(("127.0.0.1", PORT), _Handler, bind_and_activate=False)` and call `server.server_bind()` **first** (before creating folders/link or calling `_init_k8s_ctx()`). On `EADDRINUSE`, close the socket and exit 1. Call `server.server_activate()` right before `server.serve_forever()` so incoming connections get clean `ECONNREFUSED` during startup cleanup.

6. **MAJOR** — [v1.52.0-batch-webhook-start-and-waits.md], [bin/k3dm-vectordb-metrics] (Q6: Tests)
   - **What goes wrong:** Test 4 checks `must_not` ("`--help` or an unknown argument sends numbers to the Pushgateway") against a stand-in HTTP server, but its positive control calls `main([])` with the three publish functions replaced by mocks, never sending an HTTP request to the stand-in. Because `k3dm-vectordb-metrics:40` reads `K3DM_VECTORDB_PUSHGATEWAY_URL` (unlike `k3dm-webhook`'s `K3DM_PUSHGATEWAY_URL`), a test passing the wrong env var would pass "no request arrives" at the stand-in while hitting the real Pushgateway at `http://localhost:19094`.
   - **Smallest repair:** Require Test 4 to assert `K3DM_VECTORDB_PUSHGATEWAY_URL` targets the stand-in server and include a positive control that pushes to the stand-in HTTP server and observes the request.

7. **MAJOR** — [v1.52.0-batch-webhook-start-and-waits.md], [bin/k3dm-webhook], [config.py] (Q6: Test isolation)
   - **What goes wrong:**
     - Test 3 runs `bin/k3dm-webhook` without args, which creates `bin/.ask-sandbox/bash` in the real repo tree (`bin/k3dm-webhook:3638-3644`) and runs `_clear_stale_jobs()` -> `_lost_notice()` -> `_notify_job()` (`:2137`), which posts to real Slack if `SLACK_BOT_TOKEN` or `K3DM_SLACK_WEBHOOK_URL` is in the ambient environment.
     - Ambient `K3DM_COMMAND_LEDGER`, `KUBECONFIG`, and `K3DM_PUSHGATEWAY_URL` are not isolated by scratch `HOME` alone (`config.py:31,51`, `bin/k3dm-webhook:1843`).
     - In Test 6, `_posix_spawn_capture` uses module-level `RUN_DIR` (`bin/k3dm-webhook:1649`), evaluated at import time (`config.py:34`); setting `K3DM_RUN_DIR` after import would leave Test 6 writing to and asserting emptiness on the real `~/.local/share/k3d-manager/run`.
   - **Smallest repair:** Explicitly clear/override `KUBECONFIG`, `K3DM_COMMAND_LEDGER`, `SLACK_BOT_TOKEN`, `K3DM_SLACK_WEBHOOK_URL`, `SLACK_SIGNING_SECRET`, `K3DM_SLACK_ROLE_MAP`, and `K3DM_PUSHGATEWAY_URL` in subprocess tests, monkeypatch and assert `wh.RUN_DIR == tmp_path` in Test 6, and account for `bin/.ask-sandbox` in Tests 1 and 3.

8. **MAJOR** — [lifecycle.py], [v1.52.0-batch-webhook-start-and-waits.md] (Q3: "SIGKILL always"; Q4: `_run_make_target`)
   - **What goes wrong:**
     1. For `_run_make_target`, if `make` exits quickly on `SIGTERM` while a child process is still running a `SIGTERM`/`EXIT` cleanup trap within the 30s grace window, `stop_group`'s immediate `SIGKILL` upon leader exit cuts short that child's cleanup. Also Change 2 hardcodes `30` with no module constant, leaving Test 5 no clean way to shorten grace without mocking `stop_group`.
     2. In `lifecycle.py:174`, `os.waitpid(pid, os.WNOHANG)` is not wrapped in `except ChildProcessError`; if the child is reaped elsewhere before timeout, `_run_make_target` aborts before `commands.set_status(job_dir, "failed")`, leaving the job `"running"`. (Otherwise, once `os.waitpid(pid, 0)` at `:181` is replaced by `stop_group`, `_run_make_target` has no remaining unbounded wait: `_notify_job` uses 10s timeouts and `_publish_test_metrics` at `bin/k3dm-webhook:2205` uses `timeout=60`.)
   - **Smallest repair:** Name a module constant (e.g., `_MAKE_KILL_GRACE_SECONDS = 30`) in `lifecycle.py` for Test 5, document whether immediate `SIGKILL` of surviving `make` children after leader exit is intended, and handle `ChildProcessError` at `lifecycle.py:174` (matching `proc.py:62-64`).

9. **MINOR** — [v1.52.0-batch-webhook-start-and-waits.md] (Q6: Test race)
   - **What goes wrong:** Tests 5–7 rely on a 1s timeout against a shell that traps `SIGTERM` and spawns a `SIGTERM`-ignoring grandchild, without requiring a readiness handshake (as in `scripts/tests/bin/test_webhook_proc_timeout.py:86-99`). If the timeout fires before the trap is armed or the grandchild is spawned, `must_not` 3 can pass falsely even when group `SIGKILL` is broken.
   - **Smallest repair:** Require Tests 5–7 to synchronize on a ready marker/PID file written after `trap '' TERM` is installed and assert the grandchild PID was alive before timeout/`stop_group`.

10. **MINOR** — [v1.52.0-batch-webhook-start-and-waits.md], [v1.52.0-batch-webhook-start-and-waits.md] (Q5: Missing readers)
    - **What goes wrong:** Besides `test_vectordb_bug_metrics.py:2386` and `bin/k3dm-webhook-doctor:146-148`, Contract readers omits: [Makefile] (`restart-webhook`), [com.k3d-manager.webhook.plist.tmpl] (`KeepAlive: true`), [bin/k3dm-hub-deploy] / [deploy-paths.tsv], [test_webhook_proc_timeout.py] (monkeypatches `proc.os.killpg` and reads `_KILL_GRACE_SECONDS`), [bin/k3dm-cloud-request] & [bin/k3dm-cloud-bridge] (call `_spawn_capture_text`), and [vector-store.md] (documents "It takes no arguments and no flags").
    - **Smallest repair:** Record these readers in Contract readers (and decide whether to update `docs/guides/vector-store.md:325`).

Files changed: none (read-only review).

VERDICT: NOT READY
