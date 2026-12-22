## Verdict: NOT READY

`docs/plans/v1.52.0-batch-2-secrets-out-of-argv.md` (rev 1) has buildability blockers (missing `make lint` target and CI wiring, five existing test suites that fail while omitted from `Files`, and helper/sourcing mismatches), two safety bugs in the proposed `curl` helper (header-file leak + caller-trap clobber under `trap ... RETURN`, and unescaped `curl --config` header quoting), factual errors in the Facts table (notably misclassifying four real password writes in `observability.sh` as non-secret), missing secret-in-argv sites in `scripts/` and `bin/`, an unworkable Change 3 repo-check specification, and `SA-N1`/`SA-N3` test gaps.

---

### 1. Buildability: `make lint` does not exist and CI `lint` is not wired (Q6)

- **Spec:** `Change 3`, `Files` (`Makefile`), `Contract readers` (`make lint (CI lint job) gains one check`), `Acceptance SA-E1` (`command: ... && make lint`).
- **Files:** `Makefile:6,1707`, `.github/workflows/ci.yml:45-156`.
- **Problem:** `Makefile` has no `lint` target (only `lint-python` at `Makefile:1707`). `.github/workflows/ci.yml`'s `lint` job runs discrete steps (`scripts/check-hidden-text.py`, `make docs-check`, `scripts/ci/check-commit-emails`, `shellcheck`, `bash -n`, `yamllint`, `make lint-python`, `make validate-manifests`) and never invokes `make lint`. `.github/workflows/ci.yml` is not in `Files`, so `SA-E1` fails and `SA-M2` is never wired into CI.
- **Way to show:** `make -n lint` exits 2 (`No rule to make target 'lint'`); `grep -n 'make lint' .github/workflows/ci.yml` matches only `make lint-python` (`:148`).

---

### 2. Buildability & Contract Readers: Five existing BATS suites break and are omitted from `Files` and `Contract readers` (Q6)

- **Spec:** `Tests` ("every suite that sources the changed files stay green"), `Files`, `Contract readers`.
- **Problem:** Changing the listed sites breaks assertions or stubs in five existing test files not listed in `Files` or `Contract readers`:
  1. `scripts/tests/plugins/shopping_cart_seed_idempotent.bats:368,385,433,449,465,510,544-550` — 7 tests assert that secret payloads appear in `curl`'s argv (`$CURL_LOG`); `:510` literally asserts `-d {"data":{"key":"${key}"}}`. Its `curl()` stub (`:27-60`) does not read stdin for `--data-binary @-`.
  2. `scripts/tests/plugins/e2e.bats:669,685,712,724-728` — 4 tests assert `payment-encryption-key=...`, `rabbitmq-password=...`, `create secret generic e2e-keycloak-credentials`, and `--from-literal=user-password=s3cr3t-sentinel` in `$RUN_LOG` argv.
  3. `scripts/tests/plugins/keycloak.bats:50,91,114,139,186,192,321` — (a) `:192` reads `body="${args[i+1]}"` after `--data-binary`, which becomes `"@-"` when `scripts/plugins/keycloak.sh:342` moves to stdin; (b) every test mocks `_curl()`, whereas Change 1 says `_curl_with_secret_header` runs raw `curl` (bypassing `_curl` / `_run_command` / dry-run and failing all `_curl`-mocked tests).
  4. `scripts/tests/bin/smoke_test_webhook.bats:28` — the `curl` stub sets `_authed=1` only when an argv argument matches `Authorization:*`; switching `bin/smoke-test-webhook:87` to `--config <file>` fails all 4 tests.
  5. `scripts/tests/bin/cluster_up.bats:620` — asserts literal `grep -nF '_import_status=$(curl -sS -o /dev/null -w "%{http_code}"' bin/cluster-up`, which fails once `bin/cluster-up:1190-1195` uses `_curl_with_secret_header`.
- **Additional missing Contract readers & sourcing dependencies:**
  - `bin/cluster-status`, `bin/cluster-status-summary` (only conditionally sources `system.sh`/`provider.sh` when `CLUSTER_PROVIDER` is empty), `bin/rotate-webhook-token`, and `bin/smoke-test-webhook` do **not** source `scripts/lib/core.sh`. Neither do `scripts/tests/plugins/vault_seed_hub.bats:30`, `scripts/tests/plugins/shopping_cart_seed_idempotent.bats:219`, or most tests in `scripts/tests/plugins/shopping_cart.bats`.
  - `_vault_kv_put` is also called from `bin/cluster-up:1276` (spec claims only callers in `shopping_cart.sh`).
  - `_shopping_cart_store_ghcr_pat_in_vault` is called by `bin/restore-hub-ghcr-pat:64` and `bin/rotate-ghcr-pat:90`; `_seed_vault_header_file` is called by `bin/rotate-ghcr-pat:49`.
  - `vault_seed_hub_into_context` is called by `scripts/lib/providers/k3s-hostinger.sh:1092`; `SEED_K8S_BACKUP_NAME`/`SEED_K8S_BACKUP_NS` are also defaulted in `scripts/plugins/shopping_cart.sh:24-25`.
- **Way to show:** Read each cited line; run `grep -n "core.sh" bin/cluster-status bin/cluster-status-summary bin/rotate-webhook-token bin/smoke-test-webhook` (no matches).

---

### 3. Safety: `trap ... RETURN` leaks the secret header file under `set -e` and clobbers callers' `RETURN` traps (Q3)

- **Spec:** `Change 1` ("removes the file (trap on return)"), `Acceptance SA-N2`.
- **Files:** `scripts/lib/core.sh` (new helper), `scripts/plugins/keycloak.sh:685` (caller with `RETURN` trap cleaning `$wd` containing `$wd/p` admin password), and all five `bin/*` scripts (all run `set -euo pipefail`).
- **Problem:**
  1. **Leaks on `set -e` failure (both Bash 3.2 and Bash 5.3):** When `curl` fails (e.g. exit 22) inside `_curl_with_secret_header` under `set -e` (including inside `$(...)`), Bash exits without running a `RETURN` trap, leaving the mode-600 secret header file on disk (`SA-N2` violation).
  2. **Clobbers caller's `RETURN` trap (Bash 5.3; also Bash 3.2 if helper runs `trap - RETURN`):** In Bash, `RETURN` traps share one slot. Calling `_curl_with_secret_header` from `keycloak_seed_smoke_user` (`scripts/plugins/keycloak.sh:685`) overwrites its `RETURN` trap and leaks `$wd` (holding `$wd/u`, `$wd/p`, `$wd/reset.json`, `$wd/smoke-user.json`).
  3. **Leaks on `SIGINT`/`SIGTERM`:** A `RETURN` trap does not run when the process is interrupted during long `curl --max-time 90` calls (`bin/cluster-status:514`, `bin/smoke-test-webhook:88`).
  4. **Umask / location:** Spec does not mandate `umask 077` before `mktemp` or `"${TMPDIR:-/tmp}/..."` (required to keep temp files in task-private `TMPDIR` and avoid any creation-mode window).
- **Fix direction:** Run the helper body in a subshell `( umask 077; hdr=$(mktemp "${TMPDIR:-/tmp}/k3dm-curl-hdr.XXXXXX") || exit 1; trap 'rm -f -- "$hdr"' EXIT; trap 'rm -f -- "$hdr"; exit 130' INT; trap 'rm -f -- "$hdr"; exit 143' TERM; ... )`.
- **Way to show:** Tested on m4 (`GNU bash 3.2.57` and `5.3.20`):
  - `bash -euo pipefail -c 't=$(mktemp); h() { trap "rm -f \"$1\"" RETURN; false; }; h "$t"' ; test -e "$t" && echo LEAKED` -> prints `LEAKED` on both Bash 3.2 and 5.3 (and inside `$(h "$t")`).
  - `bash -c 't1=$(mktemp); t2=$(mktemp); f2(){ trap "rm -f \"$1\"" RETURN; }; f1(){ trap "trap - RETURN; rm -f \"$1\"" RETURN; f2 "$2"; }; f1 "$t1" "$t2"; test -e "$t1" && echo OUTER_LEAKED; rm -f "$t1" "$t2"'` -> prints `OUTER_LEAKED` on Bash 5.3.

---

### 4. Safety & Correctness: `curl --config` unescaped `header = "NAME: VALUE"` breaks on `"` / `\` and permits config injection on newline (Q2)

- **Spec:** `Change 1` (`writes header = "NAME: VALUE" to a mode-600 temp file, runs curl --config <file>`), `Acceptance SA-N3`.
- **Problem:** In `curl --config`, double-quoted values treat `\` as an escape (`\t`, `\n`, `\"`, `\\`) and terminate at unescaped `"`. A secret containing `"` is silently truncated; `\` is unescaped; `"` + newline injects arbitrary `curl` config directives. (Note the repo already had to add `_curl_config_quote` at `scripts/etc/argocd/platform-ops/app-cve-scan.sh:387-389` for this reason.)
  - Also in Change 1:
    - **Here-strings (`<<<`)** must be explicitly forbidden for secrets with `jq -Rs` (appends trailing `\n`, corrupting the value, and creates temp files in Bash 3.2); bare `printf '%s'` (shell builtin, never `/usr/bin/printf`, `command -p`, or `_run_command printf`) is safe.
    - **`--from-file=key=/dev/stdin`**: works for a single key on macOS/Linux (tested with `KUBECONFIG=/dev/null kubectl create secret generic ... --from-file=key=/dev/stdin --dry-run=client -o yaml`), but none of the spec's k8s Secret sites has 1 key (site 8 has 14, site 11 has 4 and 2); calling it with multiple keys fails (second read gets EOF), and it breaks if `kubectl` runs across `sudo`. For site 8 (`scripts/plugins/vault.sh:1183`), the spec must also specify accumulating the 14 `_json` strings via stdin/mode-600 file (not `jq --arg` in the loop) and encoding them as strings in `stringData` (or `@base64` in `data`), not nested JSON objects.
- **Way to show:** Tested on m4 (`curl 8.14.1`):
  - `f=$(mktemp); printf 'header = "Authorization: Bearer foo"bar\\nbaz"\n' > "$f"; curl --config "$f" --libcurl - --max-time 0.01 http://127.0.0.1:9 2>/dev/null | grep slist_append` -> `curl_slist_append(slist1, "Authorization: Bearer foo")` (truncated at `"`).
  - `printf 'header = "Authorization: Bearer foo\\tbar\\nbaz"\n' > "$f"` -> `curl_slist_append(slist1, "Authorization: Bearer foo\tbar\nbaz")` (`\t` and `\n` interpreted).
  - Using `-H "@$f"` with `Authorization: Bearer foo"bar\tbaz` preserves both `"` and `\` verbatim (still reject `\r`/`\n` in `NAME` and `VALUE`).

---

### 5. Facts Table Errors & Missing Argv-Secret Sites in `scripts/` and `bin/` (Q1)

- **Spec:** `Facts`, `Files`.
- **Factual errors in `Facts`:**
  1. **`scripts/plugins/observability.sh:362,474,978,1044` is falsely declared non-secret ("payloads are dashboards and rules, no secret; Claude read them"):** All four lines POST plaintext basic-auth passwords to Vault (`prometheus-basic-auth` and `alertmanager-basic-auth`) via `curl --data "${_payload}"` / `--data "${_am_payload}"` / `--data "${_prom_payload}"`. Additionally, `scripts/plugins/observability.sh:463` passes `$_am_password` in `python3 - "$_am_user" "$_am_password"` argv.
  2. **Row 2 (`scripts/plugins/keycloak.sh:342`):** Says "payload holds the secret from :352". Line `342` is in `_keycloak_reconcile_realm_client` (payload extracted from `$realm_json_file` at `:319`), not `_keycloak_ensure_e2e_client` (`:352`), which already pipes `--data-binary @-` at `:359` and `:367`.
  3. **Row 7 (`scripts/plugins/vault.sh:1176-1177`):** The `curl ... -d "{\"data\":${_json}}"` call is on lines `1174-1175`; lines `1176-1177` are `_err` and `return 1`.
- **Missing argv-secret sites inside files ALREADY in `Files`:**
  - `scripts/plugins/keycloak.sh:788`: `printf '%s' "$comp" | jq --arg pw "$bind_pw" '.config.bindCredential=[$pw]'` (LDAP bind password in `jq` argv).
  - `scripts/plugins/shopping_cart.sh:1072`: `_src_json=$(jq -cn --arg k "${_stripe_sk}" ...)` (Stripe secret key in `jq` argv).
  - `bin/cluster-up:1179-1186`: `sed -e "s/\${ARGOCD_CLIENT_SECRET}/${_argocd_client_secret}/g" ... "${_ldap_bind_pass_sed}"` (5 secrets in `sed` argv).
  - `bin/cluster-up:1350-1351`: `kubectl exec -i ... -- env <secrets as NAME=value, quote reworded for the commit audit> sh -c ...` (both passwords in local `kubectl` argv).
  - `bin/cluster-up:1602-1604`: `kubectl patch secret argocd-secret ... --patch "{\"stringData\":{\"oidc.keycloak.clientSecret\":\"${_argocd_client_secret}\"}}"` (client secret in `kubectl` argv).
  - `bin/cluster-status:456,468,481`: `curl ... -u "${_user}:${_password}"` (Alertmanager password in `curl` argv).
  - `bin/rotate-webhook-token:23`: `security add-generic-password -U -s k3dm-webhook-token -a k3dm -w "${NEW_TOKEN}"` (token in `security` argv).
  - `scripts/plugins/vault.sh:1877`: `_no_trace bash -c 'printf %s "$1" | base64 -d 2>/dev/null' _ "$token_b64"` (base64 Vault root token in `bash` argv).
- **Missing argv-secret sites in other `scripts/` and `bin/` files:**
  - `scripts/plugins/argocd.sh:1393`: `curl -s -H "X-Vault-Token: ${vault_token}"` (explicitly listed in `docs/bugs/2026-12-13-keycloak-admin-login-in-curl-argv.md:19`, missed by spec).
  - `scripts/plugins/hub_recovery.sh:138`: `jq -n --arg server "$server" --arg caData "$ca_data" --arg bearerToken "$bearer_token"` (ServiceAccount bearer token in `jq` argv).
  - `scripts/etc/argocd/platform-ops/notify.sh:39,65`: `-H "Authorization: Bearer ${SENDGRID_API_KEY}"` and `-d "${_PD_PAYLOAD}"` (PagerDuty routing key).
  - `scripts/etc/jenkins/cert-rotator.sh:266,270-271,293`: `jq -n --arg jwt "$jwt"`, `args+=("--data" "$data")`, `args+=("--header" "X-Vault-Token: ${VAULT_TOKEN}")`.
  - `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml:109,111,114-115,120-121`, `keycloak-credential-rotator.yaml:75,77,83,85,91,94,96,120,122-123`, `argocd-credential-rotator.yaml:112,124,126,133,136` (in-pod `curl -H`/`-d`, `jq --arg`, `kubectl patch -p` with Vault tokens, JWTs, passwords).
  - Other `curl -u`, `security -w`, `argocd login --password`, `ldap* -w`, `bash -c "$pass"`: `scripts/lib/dirservices/activedirectory.sh:202,255,314,331`, `scripts/lib/test.sh:512`, `scripts/plugins/ldap.sh:686,735-778,814,826,869-878`, `bin/cluster-sync-apps:184`, `bin/k3dm-webhook-setup:44`, `bin/k3dm-worker-setup:25`, `bin/smoke-test-jenkins:337,353,360,419,433,462,479,536,616`, `bin/run-k8s-agent-tests:21,64`, `bin/upload-jenkins-test-jobs:45,58`, `bin/test-argocd-cli:55,162,184`, `bin/test-openldap:33`, `bin/test-directory-auto-load:46,66,84`, `bin/ldap-bulk-import:415`.
- **Way to show:** `sed -n '355,365p;460,476p;970,982p;1038,1048p' scripts/plugins/observability.sh`; `sed -n '785,791p' scripts/plugins/keycloak.sh`; `sed -n '1070,1076p' scripts/plugins/shopping_cart.sh`; `sed -n '1179,1188p;1349,1355p;1601,1606p' bin/cluster-up`; `sed -n '1390,1396p' scripts/plugins/argocd.sh`; `sed -n '135,142p' scripts/plugins/hub_recovery.sh`.

---

### 6. Repo Check (`Change 3`): Guaranteed false positives with empty allow-list, and major false negatives (Q4)

- **Spec:** `Change 3` ("refuses, in `scripts/` and `bin/` (tests excluded), the four patterns above when the value comes from a variable; an allow-list file `scripts/etc/argv-secrets-allow.txt` lists any line kept on purpose with a reason (start: empty)"), `Tests` (`argv secret check passes the repo`).
- **False positives / contradictions with `start: empty` allow-list:**
  1. `scripts/lib/foundation/` is inside `scripts/` and is not excluded -> hits `scripts/lib/foundation/scripts/etc/contrib/statusline.sh:318` (`-H "Authorization: Bearer $token"`), which `What NOT to do` forbids editing.
  2. `scripts/plugins/azure.sh:157` (`--from-literal="$key=$value"`) is declared out of scope -> fails `--from-literal=…$` unless allow-listed.
  3. Existing safe `--from-literal=…$` lines: `scripts/etc/argocd/platform-ops/app-cve-scan.sh:645` (ConfigMap timestamp) and `scripts/lib/providers/k3s-oci.sh:640-641` (cluster URL and CA cert).
  4. Existing safe `-d`/`--data*` with variables: `bin/cluster-up:1625`, `bin/k3dm-worker-setup:120`, `scripts/plugins/keycloak.sh:531,549,561,741`, `scripts/plugins/loadtest.sh:215`, `scripts/etc/argocd/platform-ops/acg-expiry.sh:40`.
  5. Safe `printf 'Authorization: Bearer %s\n'` lines (`scripts/plugins/shopping_cart.sh:283`, `bin/k3dm-image-pin-drift:53`, `bin/k3dm-plan2-probe:35,40`, `scripts/etc/argocd/platform-ops/app-cve-scan.sh:447,496,616`) and Python/JS files (`scripts/lib/webhook/*.py`, `scripts/etc/loadtest/checkout.js`) if file scope and `-H`/`--header` context are not defined.
  6. Unfixed real secret sites (`observability.sh:362,474,978,1044`, `hub_recovery.sh:138`, `notify.sh:39`) will fail `argv secret check passes the repo` unless fixed or allow-listed.
- **False negatives:**
  1. **No workable rule for `-d`/`--data*`:** Sites 2, 7, 10 use generic variable names (`$client_payload`, `$_json`, `$_payload`) with no `secret|pass|token` substring. Filtering by variable name misses sites 2, 7, 10; banning all `-d`/`--data*` with `$` blocks the safe lines above.
  2. **`jq --arg` name-regex misses real sites:** `secret|pass|token|pat` misses `keycloak.sh:571` (`--arg p "$password"` if matched on arg name), `keycloak.sh:788` (`--arg pw "$bind_pw"`), `shopping_cart.sh:1072` (`--arg k "${_stripe_sk}"`), and `cert-rotator.sh:293` (`--arg jwt "$jwt"`).
  3. **Multi-line commands and array expansion:** `"${arr[@]}"` (e.g. `scripts/etc/jenkins/cert-rotator.sh:270-275`, `args+=("--header" "$token_header"); curl "${args[@]}"`) and `curl` flags split across continuation lines evade single-line `curl ... -H` regexes.
  4. **Uncovered secret-in-argv forms:** `X-Vault-Token:`, `Authorization: Basic`, `curl -u`/`--user`, `kubectl patch secret --patch`, `kubectl exec` with `env` secret assignments, `sed -e`, `security -w`, `python3 - "$pass"`.
- **Way to show:** Run a grep for the four Facts patterns across `scripts/` and `bin/` excluding only `scripts/tests/`; it matches `statusline.sh:318`, `azure.sh:157`, `app-cve-scan.sh:645`, `k3s-oci.sh:640-641`, `observability.sh:362,474,978,1044`, `hub_recovery.sh:138`, `notify.sh:39`, and `k3dm-worker-setup:120`.

---

### 7. Tests & Acceptance: `SA-N3` has no test/mutant, `SA-N1` leaves listed sites untested, and stub fidelity vs `ps` is underspecified (Q5)

- **Spec:** `Tests`, `Mutants`, `Acceptance` (`SA-N1`, `SA-N2`, `SA-N3`).
- **Problems:**
  1. **`SA-N3` ("The services receive different requests than before") has no test that fails on a broken request and no mutant:** None of the 11 tests checks that the header file parses to the exact expected `Name: Value` header (including `"`/`\`), that HTTP method/`Content-Type`/form or JSON body match the pre-fix wire request, or that the Kubernetes Secret JSON sent to `kubectl apply -f -` has `apiVersion: "v1"`, `kind: "Secret"`, exact `metadata.name`/`namespace`, and string-typed `stringData`/`data` keys matching `${_key//\//__}` (site 8) and the 4/2 keys (site 11). `## Mutants` has zero `SA-N3` mutants.
  2. **`SA-N1` leaves listed sites unexercised:**
     - **Site 5** (`bin/cluster-up:1192,1617,1622`) has no test at all.
     - **Site 4** (`bin/cluster-up:1166,1612`) is top-level script code (after line 683; no source guard), so Test 3's "(sourced function or extracted block)" cannot source `bin/cluster-up` unless Change 2 explicitly extracts those blocks into functions with a source guard; testing a copied block does not test `bin/cluster-up`.
     - **Site 1** (`keycloak.sh`, 30 lines) only runs "a keycloak.sh function" (leaves 29 lines untested); **Site 6** (4 scripts) only runs "one of site 6's scripts" (leaves 3 scripts untested).
  3. **`SA-N2` pre-fix red & `set -e` coverage:** `_curl_with_secret_header` does not exist pre-fix, so Test 8 cannot fail for the right reason on pre-fix code (must be marked as a new-helper invariant proved red via the drop-trap mutant). Test 8 should also run under `set -euo pipefail` and from a caller with an active `RETURN` trap.
  4. **Stub fidelity vs `ps`:** The spec does not require executable `$PATH` wrapper stubs (recording exact `"$0" "$@"` per `execve` call) or passthrough `jq` execution (`exec "$REAL_JQ" "$@"` after recording argv). Shell-function stubs miss child `bin/*` processes, `command`/`/usr/bin/*` calls, and unstubbed child binaries (`sed`, `python3`, `security`, `env`, `bash -c`, `/usr/bin/printf`); canned `jq` mocks hide broken `jq -Rs` filters.
- **Way to show:** Check `bin/cluster-up:683-1630` (top-level code, no source guard); compare the 11 bullets in `## Tests` and 4 items in `## Mutants` against `SA-N1`/`SA-N2`/`SA-N3` and the 11 rows of `## Facts`.

---

### Changed files

- Changed files: none (read-only review).
