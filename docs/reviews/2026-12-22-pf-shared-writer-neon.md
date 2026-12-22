# Neon review: P1 frontend forward fix (spec), 2026-12-22

Links and square brackets removed; text is otherwise verbatim.

**Verdict:** READY WITH FIXES (no blockers to the production change; 2 test/doc fixes to fold before dispatch, 2 risks to note).

### Findings

1. **Test fixture can invoke real `kubectl`/`curl` because paths are baked in at write time (unsafe test)**
   - **Section / location:** `## Tests` (2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md), port_forward_wrapper.sh
   - **Problem:** `_argocd_write_port_forward_wrapper` resolves `KUBECTL_BIN` and `CURL_BIN` via `command -v` **when writing the wrapper**, not when running it. The spec requires asserting `HOME` and `lsof` are the stubs, but does not require prepending the stub directory to `PATH` *before* calling `_hostinger_write_*_wrapper` or asserting that `KUBECTL_BIN=` and `CURL_BIN=` in the written script point inside the stub directory. If a test writes the script first and only sets stub `PATH` on execution (e.g., Test 4's `env -i`), the script ignores `PATH` for `kubectl`/`curl` and runs the real binaries against live ports `8080`, `8880`, or `18082`.
   - **Also in the same fixture:**
     - Stopping the wrapper with `kill -9` skips its `EXIT`/`TERM` trap, leaving the background `kubectl` stub (`exec /bin/sleep 60`) orphaned unless the stub records its PID to a scratch pidfile and teardown `kill -9`s only the wrapper PID plus those recorded PIDs (never a broad `pkill`).
     - `_argocd_write_port_forward_wrapper` does not `mkdir -p "$(dirname "$log_file")"` (port_forward_wrapper.sh); if a test passes a `log_file` whose parent dir does not exist, `_acquire_lock` (port-forward-wrapper.sh.tmpl) spins forever.
   - **How to show it:** Call `_hostinger_write_argocd_port_forward_wrapper` with default `PATH` and inspect `KUBECTL_BIN=` / `CURL_BIN=` in the generated file; both resolve to real system binaries regardless of the `PATH` passed later to `env -i`.

2. **Missing readers and writer under `## Contract readers`**
   - **Section / location:** `## Contract readers` (2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md)
   - **Problem:**
     - `127.0.0.2:18082` omits `cloudflared` (the public reader that returned 502): config.yml, cloudflared-config.yml.tmpl, and origins.tsv. It also cites the test install_browser_relays.bats instead of the relay installer install-browser-relays.sh.
     - `bin/argocd-port-forward.sh`, `bin/keycloak-port-forward.sh` omits writer hub-restore (`_hub_restore_ensure_pf_agent` at hub-restore, which already uses `_argocd_write_port_forward_wrapper`).
   - **How to show it:** `git grep -n '127.0.0.2:18082' scripts/etc/cloudflared/` and lines 165–187 of hub-restore.

3. **Shared template context fallback can cross clusters if `ubuntu-hostinger` is absent (`FZ-N4` risk)**
   - **Section / location:** `## Change` / `## Acceptance` (`FZ-N4`), port-forward-wrapper.sh.tmpl, k3s-hostinger.sh
   - **Problem:** The old wrapper hardcoded `--context "ubuntu-hostinger"` and failed closed if that context was missing. The shared template's `_resolve_kubectl_context` falls back to `kubectl config current-context` when `CONTEXT` is not found (for example, during `_hostinger_merge_kubeconfig`'s delete-then-mv window). On the hub, `current-context` is normally `k3d-k3d-cluster` (no `svc/frontend`, so it retries harmlessly), but if `current-context` is ever a sandbox app cluster (`ubuntu-k3s`, which also has `shopping-cart-apps/svc/frontend` + `/healthz`), `127.0.0.2:18082` would bind to the sandbox cluster and pass health checks there.
   - **How to show it:** Run the generated `frontend-browser-http.sh` with a stub `kubectl` where `config get-contexts ubuntu-hostinger` exits 1 and `config current-context` prints `ubuntu-k3s` (valid): the logged `port-forward` command uses `--context ubuntu-k3s`.

4. **Minor spec mismatch: `FZ-N3` mutant missing from `Mutants (Claude)` list**
   - **Section / location:** `## Tests` (2026-12-22-hub-frontend-forward-zombie-loop-never-restarts.md) vs `## Acceptance` (L160)
   - **Problem:** `## Acceptance` lists `# test 2; mutant - health result inverted` for `FZ-N3`, but the `Mutants (Claude):` paragraph omits that mutant (listing only 4 mutants for tests 1, 3, 3, and 4).

---

### Answers to the 5 review questions

1. **Facts & argument order:** All `file:line` citations in `## Cause` and `## Change` match `k3s-hostinger.sh` and `port_forward_wrapper.sh`. All 13 positional arguments passed to `_argocd_write_port_forward_wrapper` in the three new bodies match the old values (plus `ADDRESS` and `LOG_TAG` that were missing in the ArgoCD/Keycloak copies).
2. **Shared loop harm to frontend:**
   - `_clear_stale_listeners` (`lsof -nP -iTCP@127.0.0.2:18082 -sTCP:LISTEN -t`): scoped to `127.0.0.2:18082` only; does not touch `127.0.0.2:80` or `127.0.0.3:18083`.
   - Lock dir: `frontend-browser-http.log.lock` is distinct from ArgoCD/Keycloak; `_hostinger_refresh_browser_listener_files` (k3s-hostinger.sh:676) creates `${_ACG_STATE_DIR}/logs` before launchd starts the agent.
   - Context fallback: see Finding 3.
   - Startup wait / health loop: `STARTUP_TIMEOUT=30` and 6 consecutive failures at 5s intervals (30–60s) will not flap a healthy frontend.
   - Launchd restart: pre-existing template behavior (`trap '_cleanup; _release_lock' EXIT INT TERM HUP` without `exit` at port-forward-wrapper.sh.tmpl:70) means `SIGTERM` during an `if`/`|| true` can release the lock and continue looping until launchd's `ExitTimeOut` `SIGKILL`s it, and `_hostinger_restart_launchd` does not wait for port 18082 to free (unlike port 8080 at k3s-hostinger.sh:303,313). Same behavior already in production for ArgoCD, Keycloak, and `keycloak-browser-http`.
3. **Other existing tests breaking:** None beyond `_hostinger_refresh_access_layer restarts argocd port-forward before cloudflared` (provider_contract.bats:1098), which the spec already updates. The four `correction:` tests (provider_contract.bats:1206-1208) stub all three writers, and browser_user_listeners.bats:15 still matches `18082`.
4. **Pre-fix red & real-process safety:** All four `must_not` tests (1–4) fail on `5b356122` (Test 1: no restart; Test 2: 0 `curl` calls < 20; Test 3: `curl` never called for `/healthz`; Test 4: `ADDRESS: unbound variable`). Real-process safety needs the write-time `PATH`/`KUBECTL_BIN`/`CURL_BIN` check and scoped PID cleanup from Finding 1.
5. **Contract readers & scope:** Missing readers/writer listed in Finding 2. Scope is minimal and appropriate — no part is larger than the problem requires.

**Files changed:** none (read-only review).

