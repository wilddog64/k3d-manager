# Blind Review: `docs/plans/v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md` (rev 1)

**Verdict:** **NOT READY** — 5 blocking findings and 4 should-fix findings.

---

## Blocking Findings

### B1. `_curl` via `_run_command` turns every curl failure into `_err` (`exit 1`), making Change 1 and Test 2 mutually impossible
- **Spec section:** Facts #1; Change #1; Tests (`secret_header.bats` #2)
- **Code:** [system.sh:1416-1440](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/foundation/scripts/lib/system.sh#L1416-L1440), [system.sh:121-135](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/foundation/scripts/lib/system.sh#L121-L135), [system.sh:223-227](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/foundation/scripts/lib/system.sh#L223-L227), [system.sh:2193-2196](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/foundation/scripts/lib/system.sh#L2193-L2196), [system_overrides.sh:81-104](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/system_overrides.sh#L81-L104), [keycloak.bats:50,91,114,139,186,321](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/plugins/keycloak.bats#L50)
- **Problem:** `_curl` calls `_run_command --quiet -- curl "${curl_args[@]}"` **without** `--soft`/`--no-exit`. When `curl` exits non-zero (e.g. `22`), `_run_command_handle_failure` runs with `soft=0` and calls `_err "failed to execute ...: 22"`, which prints `ERROR: ...` to stderr and exits **`1`** — never `22`.
  - Under real `scripts/lib/system.sh` + an executable `curl` stub on `PATH` returning `22` (as the `Tests` section requires), Change 1 ("runs `_curl -H "@<file>" "$@"`; returns `_curl`'s exit code") always exits `1`, so Test 2 ("curl stub exits 22; file gone, exit 22") **fails**.
  - Conversely, if the worker bypasses `_curl` (e.g. calls `_run_command --quiet --soft -- curl` or `command curl`), all 6 existing `_curl`-mocking tests in `keycloak.bats` stop intercepting `keycloak.sh` calls and break.
  - Also note: `_run_command` does not retry and does not use `sudo` for `_curl`, and `_run_command_handle_failure` only logs the `-H @<file>` path (not the secret value) unless another argument carries a secret; however, switching `bin/cluster-up:1190,1616,1621` from bare `curl` to `_curl` newly injects `--max-time "${CURL_MAX_TIME:-30}"` (realm import at `:1190` previously had no timeout) and emits `ERROR: failed to execute ...` on stderr on failure (currently silenced only because those lines redirect `2>/dev/null`).
- **How to show it:**
  ```bash
  /bin/bash -c 'set -euo pipefail; source scripts/lib/system.sh; d=$(mktemp -d); trap "rm -rf \"$d\"" EXIT; printf "#!/usr/bin/env bash\nexit 22\n" > "$d/curl"; chmod +x "$d/curl"; PATH="$d:$PATH"; rc=0; ( _curl -sf http://example.invalid ) || rc=$?; echo "rc=$rc"'
  # Observed on m4-air.local:
  # ERROR: failed to execute curl --max-time 30 -sf http://example.invalid: 22
  # rc=1
  ```

### B2. Secrets still reach process arguments on the Mac after Change 1–3 (`keycloak.sh:212-213` omitted; `:342` left conditional despite provably carrying `_argocd_client_secret`)
- **Spec section:** Goal; Facts #4; Change #2; Tests #6; Acceptance (`SH-M1`, `SH-N1`)
- **Code:**
  - [keycloak.sh:212-213](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L212-L213) + [vault.sh:165-240](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/vault.sh#L165-L240)
  - [keycloak.sh:319-320,336-343](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L319-L343) + [bin/cluster-up:1180-1188,1210](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1180-L1210)
  - [bin/cluster-up:1291](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1291) + [shopping_cart.sh:824-836](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/shopping_cart.sh#L824-L836)
- **Problem:**
  1. **`keycloak.sh:212-213` (`_keycloak_seed_vault_admin_secret`):** calls `_vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- vault kv put "$secret_path" "${KEYCLOAK_ADMIN_PASSWORD_KEY}=${password}"`. `_vault_exec_stream` passes `password=<24-char admin password>` directly in `kubectl exec`'s argv **on the Mac** (`vault.sh:229,233,237,239`). Completely omitted from Facts #4, Change #2, and Tests.
  2. **`keycloak.sh:342` (`--data-binary "$client_payload"`):** Facts #4 and Change #2 make changing `:342` conditional on a later verifier check ("if fact 4's check finds a secret in it"), which is unbuildable for the worker (who runs before the verifier and has no sibling `shopping-cart-infra` checkout in the worktree) and contradicts "Existing tests that change" (which already edits `keycloak.bats:186-192` to read stdin for `@-`). Moreover, `bin/cluster-up:1181,1188,1210` proves it **does** carry a secret: `bin/cluster-up` substitutes `${_argocd_client_secret}` into `${_realm_json_file}` and passes `${_realm_json_file}` to `_keycloak_reconcile_realm_client ... "argocd" "${_realm_json_file}"`, putting the `argocd` client's `secret` into `curl` argv at `:342`. Change #2 must unconditionally pipe `$client_payload` via `--data-binary @-`, and Test 6 must cover `:342`.
  3. **Deferred cross-file caller (`bin/cluster-up:1291`):** `_vault_kv_put "{\"username\":\"${_ldap_user}\",\"password\":\"${_ldap_user_pass}\"}" "${_ldap_user_vault_path}"` calls `_vault_kv_put_impl` in `scripts/plugins/shopping_cart.sh:831-835`, which passes `-d "{\"data\":${_payload}}"` (with `_ldap_user_pass`) in `curl` argv on the Mac until batch 2b lands. The spec should explicitly note this as deferred to 2b (just like in-pod `kcadm.sh`) so `Goal` and `SH-M1` are accurate.
- **How to show it:**
  - Run `_keycloak_seed_vault_admin_secret` with `vault.sh` sourced and a `PATH` `kubectl` stub: `kubectl` argv contains `password=<generated>`.
  - Run `_keycloak_reconcile_realm_client` with a fixture realm JSON whose `argocd` client contains `"secret":"s3cr3t-sentinel"` and a `PATH` `curl` stub: `curl` argv contains `s3cr3t-sentinel`.

### B3. Change 3 (`_acg_keycloak_admin_token`) contradicts itself on form-encoding vs raw `-d`, and risks breaking `cluster_up.bats:332`
- **Spec section:** Change #3 (`_acg_keycloak_admin_token URL`); Tests #7; Existing tests that change; Acceptance (`SH-N2`)
- **Code:** [bin/cluster-up:1164-1167](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1164-L1167), [bin/cluster-up:1611-1614](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1611-L1614), [cluster_up.bats:325-334](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/bin/cluster_up.bats#L325-L334), [keycloak.sh:507-513](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L507-L513)
- **Problem:**
  1. **Raw `-d` does NOT URL-encode:** Today's `curl -d "...&password=${_kc_admin_pass}"` sends raw bytes (stripping CR/LF, **not** percent-encoding `&`, `+`, `%`, `=`). Change 3 prescribes `printf '%s' "client_id=admin-cli&…&password=" "$pass" | curl … --data-binary @-` (which sends raw unencoded bytes) while simultaneously saying "the password is form-encoded as today's `-d` sends it." Those two requirements contradict each other:
     - If the worker percent-encodes `$pass` (or uses `--data-urlencode "password@<mode-600-file>"` as `keycloak.sh:507-513` already does), Test 7 ("body equals today's form string") fails whenever the test password contains `&`, `+`, `%`, or `=`.
     - If the worker uses raw `printf '%s'`, the password is **not** form-encoded, and passwords containing `&`/`+`/`%` (which `keycloak.sh:208` generates via `A-Za-z0-9!@#%^&*`) break login.
     - Note also that `:1166` (`client_id=admin-cli&grant_type=password&username=admin&password=...`) and `:1612` (`client_id=admin-cli&username=admin&password=...&grant_type=password`) have different field order; Test 7 should specify the canonical form (or compare parsed form fields) and explicitly pick either byte-identical raw body or proper URL-encoding (`--data-urlencode` from a mode-600 file or percent-encoded stdin).
  2. **Unnamed existing test can break:** [cluster_up.bats:332](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/bin/cluster_up.bats#L332) asserts `grep -F -- 'localhost:${_kc_pf_port}/realms/master/protocol/openid-connect/token' bin/cluster-up`. Change 3 only writes `_acg_keycloak_admin_token URL` without specifying that `URL` is the **full token endpoint URL** (not the base URL); passing the base URL breaks `cluster_up.bats:332`, which is not listed under "Existing tests that change".
- **How to show it:**
  - `curl -s -d 'client_id=admin-cli&password=a&b+c%20d' --libcurl /tmp/d.c http://127.0.0.1:9; grep POSTFIELDS /tmp/d.c` -> `CURLOPT_POSTFIELDS, "client_id=admin-cli&password=a&b+c%20d"` (no encoding).
  - `grep -nF 'localhost:${_kc_pf_port}/realms/master/protocol/openid-connect/token' scripts/tests/bin/cluster_up.bats` -> line `332`.

### B4. `bin/cluster-up` extraction and test gaps: `:1351` has no function name, `:1192/:1617/:1622` are completely untested, and Tests 7–10 cannot run pre-fix code via `sed`
- **Spec section:** Change #3; Tests (`cluster_up_secrets.bats` #7–10, "Every must_not red on pre-fix"); Existing tests that change; Acceptance (`SH-N1`)
- **Code:** [bin/cluster-up:1164-1198](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1164-L1198), [bin/cluster-up:1350-1369](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1350-L1369), [bin/cluster-up:1602-1628](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1602-L1628), [cluster_up.bats:17-22,620-622](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/bin/cluster_up.bats#L620-L622)
- **Problem:**
  1. **`:1351` has no function name in Change 3**, yet Test 9 expects `cluster_up_secrets.bats` to extract it with `sed -n '/^function …/,/^}/p'`. Name the function explicitly (e.g. `_acg_keycloak_create_ldap_component`).
  2. **Three `bin/cluster-up` Bearer sites (`:1192`, `:1617`, `:1622`) have no test in Tests 1–10 and no mutant in Mutants 1–7.** Leaving `-H "Authorization: Bearer ..."` inline at all three lines still passes every test in `SH-E1` (`SH-N1` gap).
  3. **Tests 7–10 cannot fail on pre-fix code by finding the sentinel in argv:** None of the extracted `_acg_*` functions exist in pre-fix `bin/cluster-up` (`9bb1bef6`). `sed -n '/^function _acg_…/,/^}/p' bin/cluster-up` outputs 0 bytes, so Tests 7–10 fail with `command not found` rather than running the pre-fix code and observing the sentinel in argv (contrast the pre-fix fallback in [cluster_up.bats:17-22](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/bin/cluster_up.bats#L17-L22)).
  4. **Call-site wiring is untested:** Extracting only function definitions with `sed` never checks that `bin/cluster-up` actually calls `_acg_keycloak_admin_token` at **both** `:1166` and `:1612` (or calls `_acg_render_realm_json`, the `:1351` function, and `_acg_patch_argocd_oidc_secret` at their call sites).
  5. **Existing test description mismatch:** "Existing tests that change" cites `cluster_up.bats:620` ("greps a literal `curl` line that moves into a function: grep the new function"), but **both `:620` and `:622`** match `_import_status=$(curl -sS -o /dev/null -w "%{http_code}"`, and Change 3 does not move `:1190` into a new `bin/cluster-up` function (unless `:1190` is also extracted — which would also let a test cover `:1192`).
- **How to show it:**
  - `sed -n '/^function _acg_keycloak_admin_token()/,/^}/p' bin/cluster-up | wc -l` -> `0`.
  - `sed -n '620,622p' scripts/tests/bin/cluster_up.bats` -> both lines 620 and 622 assert the literal `_import_status=$(curl -sS -o /dev/null -w "%{http_code}"`.

### B5. `keycloak_argv.bats` Test 5 omits 12 of 30 Bearer sites (`_`-prefixed Admin API functions) and doesn't verify header delivery; Test 8's stub list misses the replacement interpreter
- **Spec section:** Tests (`Tests` intro; `keycloak_argv.bats` #5; `cluster_up_secrets.bats` #8); Acceptance (`SH-N1`, `SH-N2`, `SH-E1`)
- **Code:** [keycloak.sh:301-435](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L301-L435), [keycloak.sh:666,836](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L666), [test_helpers.bash:47-74,150-169](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/test_helpers.bash#L150-L169)
- **Problem:**
  1. Test 5 specifies "one test per **public** function that calls the Admin API (list them from fact 4)." Fact 4 does not list the functions, and only two Admin API callers are public (`keycloak_seed_smoke_user` at `:666` and `keycloak_provision_shopping_cart_realm` at `:836`). The two functions called directly by `bin/cluster-up:1210,1215` — `_keycloak_reconcile_realm_client` (`:301`, 2 Bearer sites) and `_keycloak_ensure_e2e_identity` (`:374`, 7 Bearer sites + 3 in `_keycloak_ensure_e2e_client` at `:348`) — are **`_`-prefixed** and hold **12 of the 30 Bearer lines**. Testing only public functions leaves those 12 sites (plus the create/update branches at `:358` vs `:366`, `:739` vs `:753`, `:766/:773/:776` vs `:785/:789`) uncovered.
  2. Test 5 asserts method, URL, body, and absence of token in argv, but never asserts that the copied `-H @file` actually carried `Authorization: Bearer <token>` (`SH-N2`).
  3. **Stub shadowing (`init_test_env`):** `init_test_env` (`test_helpers.bash:47-74,150-169`) defines shell functions `_run_command` (which logs and returns 0 without executing `curl` on `PATH`) and `kubectl`. If `keycloak_argv.bats` calls `init_test_env`, the `PATH` `curl`/`kubectl` stubs are bypassed and never see `execve` argv. The spec must explicitly require sourcing `scripts/lib/system.sh` + `scripts/lib/core.sh` directly without `stub_run_command`/`stub_kubectl`.
  4. **Test 8 blind spot:** `SH-E1` only lists recording stand-ins for `curl`, `jq`, `sed`, and `kubectl`. If `_acg_render_realm_json` replaces `sed` with `python3` (or `awk`/`perl`) and mistakenly passes the 5 secrets in `python3`'s argv, Test 8 passes unless the stub directory also wraps the substitution binary and checks its logged argv.
- **How to show it:**
  - `grep -n '^function ' scripts/plugins/keycloak.sh`: only `deploy_keycloak`, `keycloak_smoke_vault_preseed`, `keycloak_seed_smoke_user`, `keycloak_provision_shopping_cart_realm`, `test_keycloak` lack a leading `_`; `_keycloak_reconcile_realm_client` and `_keycloak_ensure_e2e_identity` are `_`-prefixed.

---

## Should-Fix Findings

### S1. Helper safety & test coverage gaps (`SH-M2`, `SH-N3`): missing tests for `\r`, `NAME` line breaks, `INT`/`TERM` cleanup, caller `EXIT` trap; missing `set +x` suppression
- **Spec section:** Change #1; Tests (`secret_header.bats` #1–4); Mutants #1–3; Acceptance (`SH-M2`, `SH-N3`)
- **Code:** [system.sh:277](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/foundation/scripts/lib/system.sh#L277), [shopping_cart.sh:816](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/shopping_cart.sh#L816), [bin/cluster-up:342](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L342)
- **Problem:**
  1. Test 4 only tests `VALUE` containing `\n`, leaving `\r` in `VALUE` and `\r`/`\n` in `NAME` untested (`SH-N3`).
  2. None of Tests 1–4 or Mutants 1–7 send `SIGINT`/`SIGTERM` to verify the `INT`/`TERM` traps remove the temp file and exit `130`/`143` (`SH-M2`: "or the run is stopped").
  3. Test 3 checks only a caller's `RETURN` trap, not a caller's `EXIT` trap (`bin/cluster-up:342` relies on `trap _acg_up_cleanup EXIT`).
  4. Change 1 does not suppress xtrace (`{ set +x; } 2>/dev/null`) inside the subshell before inspecting/writing `$value`; under `set -x`, bash traces the `printf` builtin and `[[ ... ]]` test to stderr (leaking `$value`), unlike `_write_sensitive_file` (`system.sh:277`) and `_vault_kv_put` (`shopping_cart.sh:816`).
- **How to show it:** Run `bash -x -c 'f(){ ( v="$1"; printf "%s\n" "$v" >/dev/null; ); }; f s3cr3t'` -> `+ printf '%s\n' s3cr3t` appears on stderr.

### S2. `scripts/plugins/keycloak.sh:788` cannot use `printf '%s' "$secret" | jq -Rs` directly because stdin already holds `$comp`
- **Spec section:** Change #2
- **Code:** [keycloak.sh:788](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L788)
- **Problem:** `:788` is `printf '%s' "$comp" | jq --arg pw "$bind_pw" '.config.bindCredential=[$pw]' > "$wd/ldapfix.json"`. Unlike `:352`, `:416`, `:571` (which use `jq -n`), stdin is already occupied by `$comp`. Specify the concrete mechanism for `:788` (e.g., write `$bind_pw` to a mode-600 file inside `$wd` and use `jq --rawfile pw "$wd/bind_pw"` — jq 1.8.2 on m4 supports `--rawfile` — or write `$comp` to `$wd/comp.json` and pipe `$bind_pw` to `jq -Rs --slurpfile comp "$wd/comp.json" '$comp[0] | .config.bindCredential=[.]'`).
- **How to show it:** Read [keycloak.sh:785-791](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L785-L791).

### S3. Change 3's `(or stdin)` for `kubectl patch --patch-file` is invalid and contradicts Test 10
- **Spec section:** Change #3 (`_acg_patch_argocd_oidc_secret`); Tests #10
- **Code:** [bin/cluster-up:1602-1604](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1602-L1604)
- **Problem:** `kubectl patch --patch-file` takes a file path (not stdin `-`), and Test 10 explicitly asserts a mode-600 patch file exists during the call and is deleted afterward. Drop `(or stdin)`.
- **How to show it:** `kubectl patch --help | grep -A2 patch-file` -> `--patch-file='': A file containing a patch to be applied to the resource.`

### S4. Minor fact / existing-test / Contract readers omissions
- **Spec section:** Facts #1, #5; Existing tests that change; Contract readers
- **Details:**
  - **Facts #1:** `keycloak.bats` mocks `_curl` at `:186` and `:321` in addition to `:50`, `:91`, `:114`, `:139` (6 sites, not 4).
  - **Facts #5:** `bin/cluster-up:1180-1185` spans `:1180-1186` (the 5 `-e` expressions are `:1181-1185`, template file is `:1186`).
  - **Existing tests that change:** `keycloak.bats:186-192` — the `--data-binary` parsing loop is `:191-196` (and `:176-178` skips in worktrees lacking `../shopping-carts/shopping-cart-infra`, so `keycloak_argv.bats` must use an inline JSON fixture).
  - **Missing Contract readers / writers:**
    - [scripts/plugins/hub_recovery.sh:358,371](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/hub_recovery.sh#L358-L371) and [scripts/k3d-manager:86](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/k3d-manager#L86) (callers of `keycloak.sh` that rely on `scripts/lib/core.sh` being sourced first).
    - [scripts/lib/webhook/lifecycle.py:396](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/lib/webhook/lifecycle.py#L396) / `bin/k3dm-webhook` (invokes `./bin/cluster-up`).
    - Rendered `${_realm_json_file}` ([bin/cluster-up:1188](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1188)): written by `_acg_render_realm_json` and read by both `bin/cluster-up:1194` (realm import) and `keycloak.sh:319` (`_keycloak_reconcile_realm_client` via `bin/cluster-up:1210`).
    - LDAP UserStorageProvider component created at [bin/cluster-up:1351](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1351): read immediately in Step 10d.7 ([bin/cluster-up:1389-1425](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L1389-L1425)) via `_acg_keycloak_ldap_provider_id`.
    - [scripts/tests/plugins/keycloak.bats:50,91,114,139,186,321](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/tests/plugins/keycloak.bats#L50): contract reader of `keycloak.sh` calling `_curl` (not bare `curl`).
  - **Existing env-var secret sites (scope note):** [keycloak.sh:285,631,724,925](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/scripts/plugins/keycloak.sh#L631) and [bin/cluster-up:756](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.52.0/review-batch2a-neon/bin/cluster-up#L756) pass secrets in environment variables (not argv); note explicitly that pre-existing env-var sites are out of scope for batch 2a so they don't conflict with the Threat model sentence.

---

## Direct Answers to Review Questions 1–6

1. **Facts & remaining Mac argv secrets:** Core line numbers mostly match (`keycloak.sh` has 30 Bearer lines; `_curl` is `system.sh:1416-1440`; `kubectl` v1.37.4 has `--patch-file`), with minor omissions in Facts #1 (`keycloak.bats:186,321`) and #5 (`:1180-1186`). Remaining Mac argv secrets after Change 1–3: `keycloak.sh:212-213` (omitted), `keycloak.sh:342` (left conditional despite carrying `_argocd_client_secret`), and `bin/cluster-up:1291` via `shopping_cart.sh:834` (deferred to batch 2b, unnoted) — see **B2**, **S4**.
2. **Helper safety & `_curl`/`_run_command`:** Subshell `EXIT`/`INT`/`TERM`, `umask 077`, `mktemp "${TMPDIR:-/tmp}/k3dm-hdr.XXXXXX"`, and CR/LF refusal are sound in design (add `{ set +x; } 2>/dev/null` inside the subshell — **S1**). `_run_command` does not retry or use `sudo` for `_curl` and only logs `@<file>`, **but** `_curl` omits `--soft`, so `_run_command` calls `_err` and exits `1` instead of curl's exit code (`22`), breaking Test 2 — see **B1**.
3. **`bin/cluster-up` extractions, order & variables:** Keeping `_kc_admin_pass`, `_kc_token`, `_keycloak_token`, `_realm_json_file`, `_ldap_bind_pass`, and `_argocd_client_secret` intact works for the three named extractions, except `:1351` has no named function (**B4**), `_acg_keycloak_admin_token` does not specify full vs base URL (**B3**), and `:1192/:1617/:1622` are left inline and untested (**B4**).
4. **Admin login form body:** Today's `curl -d` does **not** URL-encode special characters in the password (`&`, `+`, `%`, `=`), so Change 3's raw `printf | --data-binary @-` snippet contradicts its prose ("form-encoded as today's `-d` sends it") and `:1166`/`:1612` differ in field order — see **B3**.
5. **`must_not` test gaps & `PATH` stubs:** Gaps for `SH-N1` (`keycloak.sh:212-213`, `:342`, 12 `_`-prefixed Bearer sites, `bin/cluster-up:1192,:1617,:1622`, call-site wiring, and Tests 7–10 failing `command not found` rather than catching argv sentinels on pre-fix code), `SH-N2` (Test 5 doesn't verify header file contents), `SH-N3`/`SH-M2` (no `\r`, `NAME` newline, `INT`/`TERM`, or caller `EXIT` trap tests) — see **B2**, **B4**, **B5**, **S1**. `PATH` stubs do see what `ps` sees (`execve` argv), **provided** `init_test_env`'s shell-function `_run_command`/`kubectl` stubs are not loaded and Test 8 also stubs whichever interpreter (`python3`/`awk`) replaces `sed` — see **B5**.
6. **Contract readers & unnamed breaking tests:** Missing contract readers listed in **S4**; unnamed/inaccurate existing tests: `cluster_up.bats:332` (breaks if `_acg_keycloak_admin_token` takes base URL — **B3**), `cluster_up.bats:622` alongside `:620` (**B4**), and `keycloak.bats:191-196` (**S4**).

---

## Changed Files

None — read-only review (`git status --short` is clean).
