# Neon review: v1.52.0 batch 2a rev 2 (spec), 2026-12-22

Links removed; text is otherwise verbatim.

**Verdict: NOT READY** (3 blocking findings, 3 should-fix findings)

Reviewed v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md (rev 2) against `k3d-manager-v1.52.0` at `382d0dec` on `m4-air.local` (read-only).

---

### Blocking findings

1. **B1 — `_curl_with_secret_header NAME VALUE` cannot pass Test 6 under `set -x` (`## Change` 1, `## Tests` #6, `## Mutants` #4, `SH-N3`)**
   - **Where:** v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md, #L134, #L170.
   - **Problem:** With signature `_curl_with_secret_header NAME VALUE [curl args…]`, `VALUE` is expanded by the caller before Bash enters the helper body. When the caller runs `set -x`, Bash writes the expanded call line (`+ _curl_with_secret_header Authorization 'Bearer s3cr3t-sentinel-123' ...`) to stderr before `{ set +x; } 2>/dev/null` on line 1 of the helper ever runs. Test 6 (`caller runs set -x; the value is not in stderr`) is therefore impossible to pass as specified.
   - **How to show it:** Reproduced on both `bash` 5.3.20 and `/bin/bash` 3.2.57:
     ```sh
     bash -c '_curl_with_secret_header() ( { set +x; } 2>/dev/null; echo inside; ); secret="s3cr3t-sentinel-123"; set -x; _curl_with_secret_header Authorization "Bearer $secret" -sf https://example.com'
     # stderr: + _curl_with_secret_header Authorization 'Bearer s3cr3t-sentinel-123' -sf https://example.com
     ```
   - **Fix:** Pass the secret by variable name (e.g., `_curl_with_secret_header NAME PREFIX VALUE_VAR [curl args…]` or `NAME VALUE_VAR` using `${!var}` after `set +x`, matching how vault_secrets_no_argv.bats keeps secrets out of the caller's xtrace), or explicitly scope Test 6 and `SH-N3` to helper-internal tracing only (not the caller's positional-arg expansion).

2. **B2 — Wrapping `_curl` in a subshell makes `_keycloak_reconcile_realm_client` silently succeed on a failed PUT (`## Change` 1–2, keycloak.sh, cluster-up)**
   - **Where:** keycloak.sh:338-346 called from bin/cluster-up:1210.
   - **Problem:** Today, `_keycloak_reconcile_realm_client` calls `_curl -sf -X PUT ... >/dev/null` with **no** `|| return 1`, followed by `_info "[keycloak] Reconciled client '$client_id' in realm '$realm_name'"` (`:345`). Previously, a failed PUT killed the shell via `_run_command` → `_err` (`exit 1`, system.sh:2193-2196). Because Change 1 moves `_curl` into a subshell `( … )` so `_err` only exits the subshell, and `bin/cluster-up:1210` calls `if _keycloak_reconcile_realm_client ...; then` (which disables `set -e` inside the function), a failed PUT now falls through to `_info`, returns `0`, and skips `_acg_fail` at `bin/cluster-up:1230`. (The other 29 Bearer calls in `keycloak.sh` are all checked via `if !`, `|| return 1`, `|| exit 1`, or output validation; `:338-343` is the only unchecked one.)
   - **How to show it:** Reproduced under `set -euo pipefail`: calling `_keycloak_reconcile_realm_client` inside `if _keycloak_reconcile_realm_client; then` when the subshell helper runs `_err` prints `ERROR: failed to execute curl: 22`, then `INFO: [keycloak] Reconciled client argocd`, and enters the `then` branch.
   - **Fix:** Add `|| return 1` to the PUT call at `keycloak.sh:338-343` in Change 2 and test that `if _keycloak_reconcile_realm_client ...; then` takes the `else` branch when `curl` fails.

3. **B3 — Subshell `INT`/`TERM` trap blocks on foreground `curl`, fails on `/bin/bash` 3.2 for `&` `INT`, and Mutant 3 is not caught on `TERM` (`## Change` 1, `## Tests` #5, `## Mutants` #3)**
   - **Where:** v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md, #L132-L133, #L169-L170.
   - **Problem:** Verified on both `bash` 5.3.20 and `/bin/bash` 3.2.57:
     1. Running `_curl` in the foreground inside `( … )` with `TERM`/`INT` traps causes Bash to defer signal traps until `_curl` exits (`sleep 2` ran the full `2.02s` before firing `TERM`/`INT` traps). On `--max-time 0` sites this delays/blocks shutdown on `SIGTERM`, and in Test 5 it waits out the stub's sleep.
     2. Switching to `_curl ... & child=$!; wait "$child"` fixes prompt signal handling, **but** POSIX redirects stdin of a non-interactive background job to `/dev/null`, which breaks every `--data-binary @-` caller (`keycloak.sh:342,358,366,386,403,419,430`) unless the helper saves stdin first (`exec 3<&0; _curl ... <&3 & child=$!; wait "$child"` and kills `"$child"` in the `INT`/`TERM` trap).
     3. In Test 5, launching the helper with shell `&` makes POSIX set `SIGINT` to `SIG_IGN`; `/bin/bash` 3.2 refuses to override an ignored `SIGINT` via `trap`, returning `rc=0` instead of `130`. Furthermore, dropping `INT`/`TERM` traps while keeping `EXIT` (Mutant 3) **still** runs the `EXIT` trap, removes the file, and exits `143` on `SIGTERM` on both `bash` 5.3 and `/bin/bash` 3.2 (and in `bg_wait` mode on `bash` 5.3, `SIGINT` also exits `130` with the file removed while leaving the child orphaned).
   - **How to show it:**
     - Foreground `sleep 2` + `TERM` trap: `rc=143 dt=2.02s`. Foreground `sleep 2` + `EXIT`-only on `TERM`: `rc=-15 (143) dt=0.31s exists=False marker=EXIT`.
     - Background `( trap '...; exit 130' INT; sleep 2 ) & kill -INT $!` on `/bin/bash` 3.2: `rc=0`.
     - `exec 3<&0; cat <&3 & child=$!; wait "$child"` verified on both `bash` 5.3 and `/bin/bash` 3.2 to preserve piped stdin (`secret-body`) and terminate in `0.31s` on `TERM`/`INT`.
   - **Fix:** Specify `exec 3<&0; _curl -H "@${hdr}" "$@" <&3 & child=$!; wait "$child"` with `INT`/`TERM` traps killing `"$child"`, removing `"$hdr"`, and exiting `130`/`143`. In Test 5, start the helper in a process with default (non-ignored) `SIGINT` (not shell `&`), use a long-enough sleep stub (e.g. `10s`), and assert prompt exit (`< 2s`), `143`/`130`, header file gone, and stub child terminated so Mutant 3 is reliably red.

---

### Should-fix findings

4. **S1 — Test 14 false-positives on `bin/cluster-up:1581` and omits the `sed` realm-secret site (`## Tests` #14)**
   - **Where:** v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md; bin/cluster-up:1579-1581 and :1180-1186.
   - **Problem:** `bin/cluster-up:1579-1581` (outside any function) runs `kubectl patch cm coredns ... --patch "$(python3 -c ...)"`. Banning "`--patch` with inline JSON" outside functions will trip on that CoreDNS ConfigMap patch unless scoped to Secret / `argocd-secret` / `stringData` / `clientSecret`. Conversely, Test 14 omits the fifth inline secret pattern (`sed -e` referencing `ARGOCD_CLIENT_SECRET` / `LDAP_BIND_CREDENTIAL` at `:1180-1186`).
   - **Fix:** Scope the `--patch` assertion to secret patches and add a forbidden check for inline `sed` secret substitutions.

5. **S2 — `SH-N2` has no pre-fix red test and zero mutants, and Tests 11–13 omit explicit stub/body requirements (`## Acceptance` `SH-N2`, `## Tests` preamble & #11–12, `## Mutants`)**
   - **Where:** v1.52.0-batch-2a-secret-helper-keycloak-cluster-up.md, #L145-L151, #L169-L175, #L222-L223.
   - **Problem:** `SH-N2` ("Keycloak or Kubernetes receive a different request than before") cannot fail on current code because current code *is* the baseline, yet none of Mutants 1–12 mutates a Keycloak or Kubernetes request (Mutants 6–12 only reintroduce argv leaks for `SH-N1`, and Mutant 5 only tests helper quoting in Test 1). Also:
     - Test 11 does not explicitly state that method, URL, and request body (`--data-binary @...` and `redirectUris` JSON) are checked against golden captures (contradicting `## Contract readers`, which says "tests 7–11 compare with golden captures").
     - The `## Tests` preamble only describes stdin and file-content/mode recording for the `curl` stub, not for `kubectl` (which Tests 12 and 13 require to verify stdin order for `KC_ADMIN_PASS`/`LDAP_BIND` and `--patch-file` content + mode 600).
   - **Fix:** Add request-mutation mutants for `SH-N2` (e.g., wrong field order in Test 9, wrong/missing substitution in Test 10, missing `--max-time 0` or altered `redirectUris` body in Test 11, swapped stdin secret order in Test 12, altered JSON key in Test 13), and document `kubectl` stub stdin and `--patch-file` recording in the preamble and Test 11–12 assertions.

6. **S3 — Factual line numbers, function list, and minor extraction ambiguities (`## Goal`, `## Facts`, `## Change`, `## Existing tests`, `## Contract readers`)**
   - `bin/cluster-up:1291` (in `Next batches` and `## Goal`): `_vault_kv_put` is at bin/cluster-up:1276 (`:1291` is `kubectl exec -i ... ldapwhoami`).
   - `cluster_up.bats:332` (in `## Change` 3 and `Existing tests`): the grep for `localhost:${_kc_pf_port}/realms/master/protocol/openid-connect/token` is at cluster_up.bats:342 (`:332` is `[[ "$line" != *'"8880" "8080"'* ]]`).
   - `keycloak_provision_shopping_cart_realm` (`keycloak.sh:836`, in `## Facts` 4): has **0** Bearer lines directly; the 30 Bearer lines are across 9 functions (`_keycloak_reconcile_realm_client` 2, `_keycloak_ensure_e2e_client` 3, `_keycloak_ensure_e2e_identity` 7, `_keycloak_smoke_ensure_client` 2, `_keycloak_smoke_ensure_user` 4, `_keycloak_smoke_set_password` 1, `keycloak_seed_smoke_user` 1, `_keycloak_smoke_ensure_realm` 4, `_keycloak_smoke_ensure_ldap_component` 6).
   - `## Change` 2 (`keycloak.sh:788`): says `$wd` is "(already removed by that function)", but `$wd` is created/removed by caller `keycloak_provision_shopping_cart_realm` (keycloak.sh:878-880), not `_keycloak_smoke_ensure_ldap_component`; remove the temp password file inside `_keycloak_smoke_ensure_ldap_component` right after `jq --rawfile`.
   - `## Change` 3: specify whether `_acg_keycloak_admin_token` outputs the raw HTTP response (leaving `grep|sed` at `:1167` and `python3` at `:1614` at the call sites) or the parsed token, remove the now-dead `_ldap_bind_pass_sed` line at bin/cluster-up:1179, and have `_acg_render_realm_json` create `OUT` atomically with `os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)` so newly created files have no 0644 window.
   - `## Goal` env-var scope note: also list bin/cluster-up:1001 (`ARGOCD_APP_CLUSTER_TOKEN`) and bin/cluster-up:1214 (`E2E_KC_CLIENT_SECRET`, `E2E_KC_USER_PASSWORD`).
   - `## Contract readers`: also note Makefile:214,224, lifecycle.py:396-398, and the transitive `hub_recovery.sh` readers (`hub_data.sh:28`, `hub_snapshot.sh:19`, `k3s-hostinger.sh:1109`, `hub_recovery.bats:9`, all of which load `core.sh` via `scripts/k3d-manager:86` or `init_test_env`).

---

### Answers to questions 1–6 (summary of verified items)

1. **Remaining Mac argv secrets:** None after Changes 1–3, aside from the two Vault sites explicitly deferred to 2b (`keycloak.sh:212-213` and `bin/cluster-up:1276`, miscited as `:1291`). Fact/line discrepancies are in S3.
2. **Helper safety & `_run_command`:** `_curl` calls `_run_command --quiet -- curl ...` (system.sh:1439) with no `sudo` and no retry; on failure `_run_command_handle_failure` (system_overrides.sh:78-105) only prints `-H @<path>`, never file contents. `curl -H @file` with `"` and `\` verified exact via `--libcurl` on curl 8.14.1; `jq --rawfile` and `jq -Rsc` verified byte-identical to `--arg` on jq 1.8.2. However, `set -x` (B1), subshell `_err` return in `_keycloak_reconcile_realm_client` (B2), and `INT`/`TERM` traps (B3) must be fixed.
3. **Cluster-up ordering & variables:** All downstream variables (`_kc_token`, `_realm_json_file`, `_import_status`, `_ldap_bind_pass`, `_keycloak_token`, `_argocd_client_uuid`) and step ordering are preserved (clarify `_acg_keycloak_admin_token` return format and dead `:1179` per S3).
4. **Admin login form body:** Verified via `curl --libcurl` that `printf '%s' ... | curl -sf -X POST --data-binary @- -H 'Content-Type: application/x-www-form-urlencoded' URL` sends the identical `CURLOPT_POSTFIELDS` bytes, length, method, and `Content-Type` as today's `-d "..."` (including `!@#%^*`).
5. **`must_not` coverage & `PATH` stubs:** `SH-N2` has no pre-fix red test and no post-fix mutants (S2); `SH-N3` fails on Test 6 (B1) and has broken signal/mutant checks in Test 5 / Mutant 3 (B3). `PATH` stubs for `curl`, `jq`, `sed`, `kubectl`, `python3` see what `ps` sees (none are invoked by absolute path or `sudo`; `env` at `bin/cluster-up:1351` is an argument to `kubectl`), provided the `kubectl` stub also records stdin and `--patch-file` content/mode (S2).
6. **Contract readers & existing tests:** Only the two named existing test sites break (`keycloak.bats:191-196` and `cluster_up.bats:620,622`); `cluster_up.bats:342` (miscited as `:332`) stays green; `_agent_audit` `if`-count check stays green (note `_keycloak_ensure_e2e_identity` is already at the cap of `8`, so do not add an `if` there). Minor contract-reader additions are in S3.

---

**Files changed:** none (read-only review).

