# Neon review: v1.52.0 batch 2a rev 3 (spec), 2026-12-22

Links removed; text is otherwise verbatim.

## Verdict: READY (0 blocking findings; 3 minor spec notes)

Rev 3 of v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md is buildable, safe, and matches the branch head (`m4-air.local`, bash 5.3.20 and `/bin/bash` 3.2.57, curl 8.14.1, jq 1.8.2, kubectl v1.37.4).

---

## Findings (non-blocking)

1. **Wrong paths (and missing transitive callers) in `Contract readers`**
   - **Section:** `Contract readers` (v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md:237)
   - **Mismatch:** Lists `scripts/lib/hub_data.sh:28` and `hub_snapshot.sh:19`, neither of which exists in `scripts/lib/`. Both live in `scripts/plugins/`: hub_data.sh:28 and hub_snapshot.sh:19.
   - **Transitive callers:** bin/dr-drill:91 sources `hub_data.sh` without sourcing `scripts/lib/core.sh` (safe today because `dr-drill` invokes `hub_data_restore` through `scripts/k3d-manager` and never calls a Keycloak Bearer helper directly); bin/cluster-down:97 sources `hub_snapshot.sh` (already sources `core.sh` at `:31`).
   - **How to show:** `ls scripts/lib/hub_data.sh scripts/lib/hub_snapshot.sh` fails; `grep -rn 'hub_recovery\.sh' scripts/ bin/` shows `scripts/plugins/hub_data.sh:28` and `scripts/plugins/hub_snapshot.sh:19`.

2. **Existing `if ! _curl` / `_curl || return 1` callers now continue (warn and return 0) instead of hard-exiting in `_err`**
   - **Section:** `Facts` (Fact 4), `Change` (Change 2), `Acceptance` (`SH-M2`) (v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md:54-56, L102-L105, L270-L271)
   - **Detail:** Before this batch, `_curl` → `_run_command` → `_err` ran `exit 1` in the **current shell**, so any non-subshell `if ! _curl` or `_curl || return 1` terminated the whole script immediately. Putting `_curl` inside the helper subshell means those callers now actually execute their written failure handlers:
     - keycloak.sh:698, :529, :573 inside `keycloak_seed_smoke_user` (called at hub_recovery.sh:371 as `keycloak_seed_smoke_user || return 1`): previously hard-exited 1 on `curl` failure; now logs `_warn` and returns `0`, so `hub_recovery_reconcile` continues.
     - keycloak.sh:736, :739, :753 inside `_keycloak_smoke_ensure_realm` (called at bin/cluster-up:1236 and keycloak.sh:899): previously hard-exited 1 (even on a 404 at `:736` where the `if !` is meant to create a missing realm); now `:736` creates the realm and `:739`/`:753` return `1`, so `bin/cluster-up:1236` takes its `else _warn` branch and continues (and cleans up `_kc_pf_pid` / `_realm_json_file`).
     - keycloak.sh:773, :789 inside `_keycloak_smoke_ensure_ldap_component` (called at keycloak.sh:904): previously hard-exited 1; now `case $?` logs `_warn` and returns `0`.
   - **Why non-blocking:** Every one of those callers explicitly documents and implements warn-and-return-0 (`keycloak.sh:674`, `:855`, `bin/cluster-up:1239`) or fallback creation (`keycloak.sh:736`), and the only unchecked failure (`keycloak.sh:338-343`) is fixed by `|| return 1`. Just note that `SH-M2` ("stops the step, as before") applies to the required steps, while the smoke/warn-only callers now follow their written non-fatal branches instead of dying in `_err`.
   - **How to show:** Run `keycloak_seed_smoke_user` against a stub `curl` returning 22 on `/admin/realms/shopping-cart`: pre-fix exits 1 via `_err`; post-fix logs `_warn` and returns 0.

3. **`_acg_render_realm_json`: `os.open(..., 0o600)` does not tighten an existing file's mode**
   - **Section:** `Change` (Change 3, `_acg_render_realm_json`) (v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md:117-121)
   - **Detail:** `os.open(OUT, O_WRONLY|O_CREAT|O_TRUNC, 0o600)` sets mode `0600` only when creating `OUT`. In `bin/cluster-up:1187`, `mktemp` already creates `0600`, so production is fine; in a test or caller that pre-creates `OUT` under umask `022`, mode would stay `0644` unless the Python snippet also calls `os.fchmod(fd, 0o600)`. Adding `os.fchmod(fd, 0o600)` makes the mode-600 invariant unconditional.
   - **How to show:** `touch out && python3 -I -c 'import os,sys; fd=os.open(sys.argv[1], os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o600); os.close(fd)' out && stat -f '%Lp' out` prints `644`.

*(Minor line-number nits only: `keycloak.sh:507-513` → `:508-515`; `test_helpers.bash:47-74, :150-169` → `:40-77, :84-125, :149-167`; `Contract readers` cites `bin/cluster-up:1389-1425` for `_acg_keycloak_ldap_provider_id`, whose definition is `:273-287` and Step 10d.7 call site is `:1389`.)*

---

## Answers to the 6 Review Questions

1. **Facts true (`file:line`)? Remaining secrets in process arguments on the Mac after Changes 1–3?**
   - All core `file:line` facts check out: 30 `Authorization: Bearer` lines across the exact 9 functions in keycloak.sh (2+3+7+2+4+1+1+4+6 = 30), `_keycloak_ensure_e2e_identity` has exactly 8 `if` statements (at `agent_rigor.sh` limit), `jq --arg` secret sites at `:352`, `:416`, `:571`, `:788`, `--data-binary "$client_payload"` at `:342`, and all six `bin/cluster-up` sites (`:1164-1167`, `:1180-1186`, `:1190-1195`, `:1351`, `:1602-1604`, `:1611-1627`). Only the minor path/line nits in Finding 1 above differ.
   - **Remaining Mac argv secrets after Changes 1–3:** Only the two Vault sites explicitly scoped out to batch 2b in `## Goal`: keycloak.sh:212-213 (`vault kv put` password arg) and bin/cluster-up:1276 (`_vault_kv_put` → `shopping_cart.sh:831-835`). All other secret sites in both files already use pipes/stdin (`bin/cluster-up:275`, `:746`, `:758`, `:1278`, `:1291`, `:1335`; `keycloak.sh:229-239`, `:471-474`, `:508-515`, `:586-600`, `:799-821`) or pre-existing env vars (`keycloak.sh:285`, `:631`, `:724`, `:925`; `bin/cluster-up:756`, `:1001`, `:1214`).

2. **Helper correctness, `_curl`/`_run_command`, bash 3.2 parity, and callers that now continue:**
   - **Probed on bash 5.3.20 and `/bin/bash` 3.2.57:** `exec 9< <(printf '%s: %s\n' "$1" "$2")` with `_curl -H @/dev/fd/9 "$@"` passes the header byte for byte (`"`, `\`, `%d` intact; verified via `curl 8.14.1 --libcurl`), preserves stdin (`--data-binary @-`), leaves zero files in `TMPDIR` and `HOME` during and after the call, preserves caller `RETURN`/`EXIT` traps, `$-`, and caller's own fd 9, disables xtrace inside the subshell via `{ set +x; } 2>/dev/null`, and exits 2 before calling `_curl` on `\n` or `\r` in either `$1` or `$2`.
   - **`_curl` / `_run_command` (system.sh:1416-1440, system.sh:132-194, system_overrides.sh:17-106):** No retry, no `sudo` (`--quiet` only, so `prefer_sudo=0`/`require_sudo=0` and `PATH` resolution is preserved), does not close fd 9, and on failure `_err` logs only `-H @/dev/fd/9` (never the secret) and exits 1 (ending only the subshell).
   - **Probed on bash 5.3 and 3.2:** `jq --rawfile pw <(printf ...)` and `KUBECONFIG=/dev/null kubectl patch --local -f - --type merge --patch-file <(printf ...)` and `printf '%s\0...' | jq -Rs 'split("\u0000") ...'` all work identically on both shells. (Note: sourcing `keycloak.sh` itself transitively sources `vault.sh` which uses `declare -A` and requires bash 4+, matching `scripts/k3d-manager` and `bats`.)
   - **Callers that now continue after failure:** See Finding 2 (`keycloak_seed_smoke_user` / `hub_recovery.sh:371`, `_keycloak_smoke_ensure_realm` / `bin/cluster-up:1236` / `keycloak.sh:899`, and `_keycloak_smoke_ensure_ldap_component` / `keycloak.sh:904`). The one unsafe silent-continuation site (`keycloak.sh:338-343`) is fixed by `|| return 1`.

3. **Do the `bin/cluster-up` extractions keep order and variables?**
   - Yes. All six extracted functions keep the exact execution order and leave every downstream variable (`_kc_token`, `_kc_pf_port`, `_realm_json_file`, `_import_status`, `_keycloak_token`, `_argocd_public_url`, `_kc_pod`, `_kc_admin_pass`, `_ldap_bind_pass`) intact in the caller. `_ldap_bind_pass_sed` (`:1179`) and `_realm_json` (`:1180`) are dead after `:1188` and safe to drop.

4. **Is the admin login form body identical to today's `-d`?**
   - Yes. Verified with `curl 8.14.1 --libcurl` using `s3cr3t!@#%^*()_+=`: both `-d "client_id=..."` and `printf '%s' "client_id=..." | curl ... --data-binary @- -H 'Content-Type: application/x-www-form-urlencoded'` produce identical `CURLOPT_POSTFIELDS` bytes, length, `POST` method, and `Content-Type` header. Both per-site field orders (`:1166` and `:1612`) are preserved, and keeping special characters unencoded matches today's `-d` behavior.

5. **Which `must_not` has no test failing on the current code? Do `PATH` stubs see what `ps` would see?**
   - **`SH-N1`:** Fails red on current code via Tests 7, 8 (`keycloak_argv.bats`) and Test 14 (`cluster_up_secrets.bats`); Tests 9–13 cover the new functions via mutants 7–11.
   - **`SH-N2`:** Has no test that fails on unmodified pre-fix code (by definition, the current code sends the baseline requests); proven red by request-altering mutants 14–19.
   - **`SH-N3`:** Has no behavioral red test on pre-fix code because `_curl_with_secret_header` does not exist yet (Tests 1–6 fail only with `command not found` pre-fix); proven red by mutants 1–4 (and mutant 5 for Test 1).
   - **`PATH` stubs vs `ps`:** Yes. Without `init_test_env`, `_curl` invokes `curl` via `PATH` (because `_run_command --quiet -- curl` does not invoke sudo or rewrite to `/usr/bin/curl`), and `jq`, `sed`, `kubectl`, `python3` all execute via `PATH`. Executable stubs receive the exact `execve` argv that `ps` sees (and verified on bash 5.3 and 3.2 that executable `jq`/`kubectl` stubs forward `/dev/fd/63` cleanly). Bash's `<(printf ...)` runs builtin `printf` in a forked bash subshell without `execve`, so no secret enters `ps`. Asserting each stub was called prevents full-path bypasses.

6. **Missing readers/writers under `Contract readers`, or unnamed existing tests that break?**
   - **Readers/writers:** Only the wrong `scripts/lib/` prefix for `hub_data.sh` / `hub_snapshot.sh` and transitive `bin/dr-drill:91` / `bin/cluster-down:97` noted in Finding 1.
   - **Existing tests:** Audited all tests referencing `keycloak.sh`, `bin/cluster-up`, and `core.sh`. No unnamed existing test breaks; the only existing tests requiring edits are the ones already named (keycloak.bats:191-196 and cluster_up.bats:620, :622, with `:342` preserved).

---

## Files Changed

None (read-only review; `git status --short` empty).

