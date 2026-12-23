# Neon review: v1.51.1 batch 2b rev 1 (spec), 2026-12-23

Links removed; text is otherwise verbatim.

Blind, read-only review of v1.51.1-batch-2b-vault-secrets-out-of-argv.md per review-2026-12-23-batch-2b.md. No files were modified.

---

## Findings

### 1. Three secret-in-argv sites remain in `scripts/plugins/shopping_cart.sh` (Unsafe / conflicts with `VS-E4`)
- **Section:** `Facts` → `Sites that need the fix (19)`, `Found, not in this batch`, `Acceptance` (`VS-E4`) (v1.51.1-batch-2b-vault-secrets-out-of-argv.md, L311-L319, L353-L358)
- **Code:**
  - `shopping_cart_reconcile_product_catalog`: `kubectl exec ... postgresql-products-0 -- psql -U postgres -c "ALTER USER postgres PASSWORD '${_pg_pass_products}';"` puts the products DB password directly in local `kubectl` argv on the Mac.
  - `shopping_cart_reconcile_order_service`: `kubectl exec ... postgresql-orders-0 -- psql -U postgres -c "ALTER USER postgres PASSWORD '${_pg_pass_orders}';"` puts the orders DB password directly in local `kubectl` argv on the Mac.
  - `_ssm_join_agent_worker` calling `ssm_exec`: passes `K3S_TOKEN=${k3s_token}` to `ssm_exec`, which places it in both `jq -cn --arg cmd "${command}"` and `aws ssm send-command --parameters "${params}"` on the Mac.
- **Impact:** None of these three are listed under the 19 sites or under `Found, not in this batch`. The first two run during `cluster-up` right after 2b-2 seeds those passwords, so live check `VS-E4` (zero secret lines in `cluster-up` process arguments) will fail even after batch 2b lands. Either fix them in 2b-2 (note shopping_cart.sh already has the safe stdin `base64 -d` + `psql -v pw="$p"` pattern) or list them under `Found, not in this batch` and narrow `VS-E4`.
- **How to show it:** Run `grep -nE 'ALTER USER postgres PASSWORD|K3S_TOKEN=' scripts/plugins/shopping_cart.sh` and inspect ssm.sh; calling `shopping_cart_reconcile_order_service` with `_pg_pass_orders=s3cr3t-sentinel` and a logging `kubectl` stub logs `s3cr3t-sentinel` in `kubectl` argv.

### 2. Sites 12 and 15 do not stop on a failed payload build, contradicting Change's top rule and `VS-M2` (Wrong)
- **Section:** `Change` (top rule, L128-L129), `Change` → `Part 2b-3` item 11 (L164), `Tests` (`service_secret_argv.bats`, L230-L241), `Acceptance` (`VS-M2`, L332-L333)
- **Code:**
  - Site 12: `_observability_seed_prometheus_vault_entry`
  - Site 15: `observability_rotate_prometheus_basic_auth`
- **Impact:** Unlike Sites 14 (observability.sh) and 16 (observability.sh), neither Site 12 nor Site 15 checks the exit code or non-emptiness of `_observability_prometheus_vault_payload` (which runs `python3`), and `observability.sh` does not set `set -e`. Change item 11 only replaces `--data` with `printf '%s' "<payload>" | curl … --data-binary @-` ("with the other flags unchanged"), so a failing `python3` still calls `curl` with a 0-byte body — violating `VS-M2` ("If the JSON step fails, the function sends no empty or partial secret"). Moreover, `service_secret_argv.bats` contains no test for a failed JSON build at any of sites 12–19 (only `curl` failure in test 5).
- **How to show it:** Override `_observability_prometheus_vault_payload() { return 1; }` (or stub `python3` to exit 1) and run `_observability_seed_prometheus_vault_entry` or `observability_rotate_prometheus_basic_auth` with a logging `curl` stub: `curl` is still invoked with an empty body. Add an explicit non-empty/rc guard before `curl` at Sites 12 and 15 (cleaning up `_vault_hdr`) and a `VS-M2` test in `service_secret_argv.bats`.

### 3. `shopping_cart_argv.bats` Test 4's `"leaves no file in TMPDIR"` check is vacuous on macOS (Wrong / broken test)
- **Section:** `Change` → `Part 2b-2` item 9 (L157) and `Tests` → `shopping_cart_argv.bats` test 4 (L224-L225)
- **Code:** `_shopping_cart_store_ghcr_pat_in_vault`
- **Impact:** Lines 299 and 301 call bare `mktemp`. On macOS, `/usr/bin/mktemp` with no arguments ignores `TMPDIR` and creates files in `/var/folders/...` (already documented in secret_header.bats). Because of this, Test 4's assertion that a failed `jq` "leaves no file in `TMPDIR`" passes **even if the worker forgets `rm -f "${_hdr}" "${_body}"`**, leaving the Vault root token file behind in `/var/folders/...`.
- **How to show it:** Run `TMPDIR=/tmp/check-empty /usr/bin/mktemp` on macOS: the printed path is under `/var/folders/...`, not `/tmp/check-empty` (verified in probe: `inside_TMPDIR=False`). Fix by using `mktemp "${TMPDIR:-/tmp}/..."` (or `mktemp -t ...`) at shopping_cart.sh.

### 4. `PATH` `kubectl` stub contract drains `_vault_exec_stream --stdin` during `get pod` (Not buildable test spec)
- **Section:** `Tests` (stub contract, L191-L194, and `vault_seed_argv.bats` tests 6–8, L210-L214)
- **Code:** `_vault_container_name` called from `_vault_exec_stream`
- **Impact:** `_vault_exec_stream` runs `container=$(_vault_container_name "$ns" "$release")` in a subshell, so `_VAULT_CONTAINER_CACHE` never persists to the parent shell. On every call (unless `VAULT_CONTAINER_NAME_OVERRIDE` is set), `_vault_container_name` runs `_kubectl --no-exit -n "$ns" get pod "$pod" -o jsonpath=...` while the caller's pipe is still attached to stdin. Real `kubectl get pod` ignores stdin, so production works — but the spec says `kubectl` stubs save their stdin without restricting that to `exec -i` / `-f -` (it only specifies that restriction for `e2e.bats`'s `_run_command` stub at L260). A `PATH` `kubectl` stub that reads stdin unconditionally drains the JSON payload during `get pod`, leaving `kubectl exec -i` with only the session token and empty JSON.
- **How to show it:** Run `printf '{"password":"p1"}' | _no_trace _vault_exec_stream --stdin secrets vault -- vault kv put secret/test -` with a `PATH` `kubectl` stub that runs `cat` on every invocation (verified in probe): `get pod` consumes `{"password":"p1"}` and `exec -i` receives only `sess-tok`. Fix by specifying in `Tests` that the `PATH` `kubectl` stub reads stdin only when invoked with `exec -i` or `-f -`.

### 5. `VS-N2` has no pre-fix red test, `VS-N3` is not independently tested from `VS-N1`, and `PATH` stubs have `ps` blind spots (Wrong test claims)
- **Section:** `Tests` (L189-L199, `Red on pre-fix`, L243-L247), `Acceptance` (`VS-N2`, `VS-N3`, L334-L340)
- **Code:** `_keycloak_seed_vault_admin_secret`, `_argocd_seed_vault_admin_secret`
- **Impact:**
  1. `VS-N2` ("Vault or Kubernetes store a different path, field, key or value than before") has **no test that fails on the current code** — current code defines the golden data, so `VS-N2` is only red under mutants (1, 4, 7, 11, 19).
  2. `Red on pre-fix` claims `VS-N3` is red in 2b-1 tests 7 and 8, but `kubectl` is a shell stub, not Vault. Pre-fix code fails tests 7 and 8 because the password is in argv (`VS-N1`), not because the stub parses `@` as a filename. To genuinely assert `VS-N3`, tests 7 and 8 must require both that stdin after the token line parses as valid JSON with `.$key == $password` (for a `@`-prefixed password) **and** that the `vault kv put` command ends with lone `-` (no `KEY=@...` arg).
  3. The 8 `PATH` stubs (`curl`, `jq`, `python3`, `kubectl`, `bash`, `base64`, `security`, `openssl`) do **not** see everything `ps` sees: unstubbed binaries invoked by the plugins (e.g., `htpasswd` at observability.sh, L964; `xxd` inside `_secret_store_data`; `sh`, `awk`, `sed`, `aws`, `gh`) and any absolute-path call (e.g. `/bin/bash`) bypass `PATH` stubs completely.
- **How to show it:** Inspect `Tests` (L191-L195) and `Red on pre-fix` (L243-L247); running any of the pre-fix functions stores the exact golden path/field/key/value (`VS-N2` passes on pre-fix), and invoking `htpasswd -nbB admin s3cr3t` leaves `$STUB_LOG` untouched.

### 6. `Contract readers` omits several live readers/writers and misclassifies `openldap.sh` (Incomplete contract list)
- **Section:** `Contract readers` (v1.51.1-batch-2b-vault-secrets-out-of-argv.md)
- **Code:**
  - Site 1/2 (`vault_seed_hub_into_context`): omits caller `vault_failover_hub_into_context`.
  - Sites 4–5 (`_vault_seed_ldap_service_accounts`): lists openldap.sh as a *reader* when it is actually a *caller/writer*, and omits callers `deploy_vault` and jenkins.sh, L834.
  - Site 6 (`keycloak/admin`): omits co-writer/reader shopping_cart.sh and rotator keycloak-credential-rotator.yaml.
  - Site 7 (`argocd/admin`): omits readers bin/argocd-app-sync, smoke.py, hub_recovery.sh, and rotator argocd-credential-rotator.yaml.
  - Site 9 (`github/pat`): omits reader bin/rotate-ghcr-pat.
  - Site 19 (`e2e-keycloak-credentials`): omits E2E Job manifest reader in e2e.sh, L909-L914.
- **How to show it:** `grep -rnE 'vault_seed_hub_into_context|_vault_seed_ldap_service_accounts|keycloak/admin|argocd/admin|github/pat|e2e-keycloak-credentials' scripts/ bin/ --exclude-dir=tests`.

---

## Answers to the 6 Review Questions

1. **19 sites, missed secrets, and "Already safe":**
   - All 19 `file:line` entries in the table are exact and true against branch head.
   - Three additional secrets in shopping_cart.sh still reach local Mac process arguments after the change (**Finding 1**). All other 7 listed files (`core.sh`, `vault.sh`, `keycloak.sh`, `argocd.sh`, `observability.sh`, `hub_recovery.sh`, `e2e.sh`) have no remaining Mac-argv secret leaks outside the 19 sites.
   - Every site under `Already safe, do not change` is safe on the Mac (pipes, stdin, mode-600 files, in-pod generation, or placeholders; observability.sh puts the password in pod argv only, which the threat model explicitly defers).

2. **Value fidelity and failure handling:**
   - **Data fidelity:** Probed offline with `jq 1.8.2`, `kubectl --dry-run=client -o json`, `python3`, and `base64 -d` across values containing `"`, `'`, spaces, leading `@`, `$HOME`, `\`, embedded and trailing newlines, non-ASCII UTF-8 (`café-日本語-🔐`), and empty string `""`. All replacements (`_k8s_secret_entry` + `_k8s_secret_manifest`, `jq -Rs`/`jq -Rsc`, `python3 -c` reading `sys.stdin.read()`, `curl --data-binary @-`, `base64 -d`) produce byte-identical Vault/Kubernetes data (and fix the leading-`@` bug on Sites 6–7).
   - **Failure handling:** Sites 1, 3–11, 13–14, 16–19 preserve or tighten failure handling cleanly (Site 2 now explicitly returns 1 on manifest/`kubectl apply` failure; Site 9 cleans up files and returns 1 on `jq` failure; Site 11 returns 1 on `jq` failure without falling through to the placeholder; Site 15 intentionally leaves `curl` unchecked per `What NOT to do`). However, Sites 12 and 15 do **not** stop before `curl` when `_observability_prometheus_vault_payload` fails (**Finding 2**).

3. **Standard input delivery and bash 3.2:**
   - Stdin reaches the target through `_run_command` (none of `_kubectl`, `_curl`, or `_e2e_kc` pass `--probe`), `_e2e_kc` (detects `-`), `_curl_with_secret_header` (fd 9 verified on both `/bin/bash 3.2.57` and `bash 5.3.20`, including silent exit on refused connection with `2>/dev/null`), and `_vault_exec_stream` in production — with the critical test-stub hazard in **Finding 4**. None of the 19 sites runs inside a `while read` loop on stdin, and Site 13 frees stdin by moving its script from heredoc to `-c`.
   - **Bash 3.2:** Every *new* construct in the spec (`_k8s_secret_entry`, `_k8s_secret_manifest`, `printf '%s' | ...`, `_curl_with_secret_header`, `(set +x; ... | base64 -d)`) works identically under `/bin/bash 3.2.57` and `bash 5.3.20`. Note (pre-existing, not introduced by 2b) that vault.sh uses `declare -Ag`, so `vault.sh` and the plugins sourcing it (`keycloak.sh`, `argocd.sh`, `observability.sh`, `hub_recovery.sh`) cannot actually run under `/bin/bash 3.2.57` despite `Proofs` citing 3.2.57.

4. **Landing parts alone in order (`2b-1`, `2b-2`, `2b-3`):**
   - Yes: 2b-1 adds the `core.sh` Secret builders before 2b-3 uses them, and 2b-2 shares no files with 2b-1 or 2b-3. All runtime loaders calling Sites 2, 8, 18, 19 load `core.sh` (k3d-manager, bin/cluster-up, bin/cluster-refresh, test_helpers.bash); ghcr_pull_secret_no_argv.bats omits `core.sh` but does not enter Site 8 or Site 18. The `if`-count limit in `Limits` checks out against agent_rigor.sh (and `vault_seed_hub_into_context` is also in if-count-allowlist).

5. **`must_not` red-on-current coverage and stubs vs `ps`:**
   - See **Finding 5** (`VS-N2` has no pre-fix red test; `VS-N3` is conflated with `VS-N1` unless the stub/assertions explicitly require stdin JSON and lone `-`; `PATH` stubs miss unstubbed commands like `htpasswd`/`xxd`/`sh`/`aws` and absolute paths).

6. **Missing contract readers/writers and unnamed breaking tests:**
   - Missing contract readers/writers are listed in **Finding 6**.
   - **No other existing tests break:** All four affected test files (vault.bats, shopping_cart_seed_idempotent.bats, observability_prometheus_reseed.bats, e2e.bats) are accurately named; observability.bats, hub_recovery.bats, keycloak.bats, argocd.bats, shopping_cart.bats, and rotate_ghcr_pat.bats stay green unchanged.

---

## Verdict

**READY WITH FIXES**

## Changed files

None (read-only review; 0 files modified, working tree clean).
