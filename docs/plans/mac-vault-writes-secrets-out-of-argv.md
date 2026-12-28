# Mac-side Vault secret writes keep values out of process arguments (bug #2, part a)

**Status:** rev 5, 2026-12-28, written by the security agent (Opus 4.8), review points worked in by Claude; reviewed twice (Neon on rev 3, Astra 6.3 on rev 4: 2 blockers, 6 major, 2 minor, all worked in); no third review by the rule of two rounds; next: the build
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`
**Priority:** P2, security track, no release.
**Fixes:** `docs/bugs/2026-12-23-more-mac-scripts-put-secrets-in-argv.md` — **part a of a split** (see "Decomposition" below).
**Intent approval words:** "yes" to the handoff of the six bugs
**Intent approved:** operator, 2026-12-27
**Worker:** Luna (`gpt-6-luna`); **Verifier:** seccheck (Opus 4.8). **Live:** operator or Claude only, never the worker.
**Risk:** medium — Vault writes on the deploy path; the stored secret must be byte-identical to today.

## Decomposition of bug #2 (operator-agreed scope, 2026-12-27/28)

The bug names many sites in different idioms and risk tiers. Split so each spec is one idiom and dispatchable on its own:

- **2d-a (THIS spec) — Vault-backed secret writes off argv.** `_secret_backend_vault_put` and ldap.sh's direct `vault kv put`
  command strings → values on stdin via the existing `_vault_exec_stream`. Fixes `activedirectory.sh:69` and the deprecated
  jenkins caller *for free* through the shared backend helper. **Also in 2d-a:** `_enable_vault_ldap_connection`
  (`ldap.sh:55-68`), a Mac-side `vault write ${mount}/config … bindpass=${LDAP_BINDPASS}` that puts the bind password in
  `_vault_exec` argv (Neon MAJOR 5). It is DEAD — no caller in `scripts/` or `bin/` (grep; it is private, `_`-prefixed, not
  dispatchable) — so DELETE it rather than repair it (removing dead code that leaks a secret in argv). Confirm zero callers at
  build time; if any reachable path is found, repair it with the helper instead.
- **2d-b (next) — LDAP tool passwords in the pod.** `ldapsearch`/`ldapadd`/`ldappasswd -w/-s` via `kubectl exec`
  (ldap.sh:735-778), the trace of `_dirservice_activedirectory_validate_config` (its `-w` calls), and the sync path's `env ADMIN_PASS=… bash -s` (ldap.sh:869-891). Needs pod-side password files
  (`-y`/`-T`); **prove the OpenLDAP image's tools accept them before dispatch.** Higher risk (runs on every `make up` that
  deploys LDAP).
- **2d-c (next) — k3s join token off the Mac's argv.** `ssm.sh:97-101` + `shopping_cart.sh` callers → stdin. The ACG copy is
  accepted risk (below). Small, self-contained.
- **2d-d (tiny) — `ldap-password-rotator.yaml.tmpl` Slack URL off args** (Neon found it in the rotator review). One line; may
  ride with 2d-b.
- **Unassigned allowlist rows to place (Neon MAJOR 5).** These are in `secret-argv-allowlist` under bug #2 but had no part:
  `ldap.sh:686,814,826` (`shell-arg`) and `activedirectory.sh:199,252,314,331` (`ldap-password`, `curl-user`). They are NOT in
  2d-a's idiom (direct `vault kv put`). Assign: the `ldap.sh` `shell-arg` rows and the `activedirectory.sh` `ldap-password` rows
  go with 2d-b (LDAP tool passwords); the `curl-user` rows need their own tiny part (2d-e) — a `curl -u user:pass` → `--config`/
  `netrc` idiom. Listing them here closes the "unassigned" gap; each is fixed in its named part, not here.

**SSM accepted-risk note (operator decision, 2026-12-27), to be written into the bug doc when 2d-c is placed:** the SSM path
runs only against the **ACG throwaway sandbox** (confirmed in code: `acg-up`, `_acg_resolve_provider`; `k3s-aws.sh:142`). The
join token also travels inside the `aws ssm send-command` text, which AWS keeps in that account's command history — but that
account is **destroyed with the sandbox** and the token dies with the ephemeral cluster, so this copy is accepted, not fixed.
**Caveat:** this holds only while the SSM path targets the ACG throwaway sandbox. If it is ever pointed at a persistent AWS
account, this residual exposure returns and needs the Parameter-Store/IAM redesign (bug #2 option b).

## Defect (this spec)

Every local user on the Mac can read these values with `ps` while the command runs. Secret values go to a *new process*
(`jq`, `vault`/`kubectl exec`) in its arguments:

- `scripts/lib/secret_backends/vault.sh:64-71` `_secret_backend_vault_put`: builds `cmd="vault kv put <path> key=value …"`
  with `printf '%q'` and runs it via `_vault_exec "$ns" "$cmd" "$release"` (L71). Every `key=value`, secret values included, is
  in the command string → in the `kubectl exec` argv. Callers that reach this with secrets: `activedirectory.sh:69`
  (`secret_backend_put … AD_PASSWORD_KEY=${AD_BIND_PASSWORD} …`), and the deprecated `jenkins.sh:2155` (fixed for free).
- `scripts/plugins/ldap.sh:420` and `:543`: `printf -v script "cat <<'EOF' | vault kv put %s -\n%s\nEOF"` then
  `_vault_exec … "$script"` — the heredoc *body* (`%s`, the secret) sits inside `$script`, passed as a `kubectl exec`
  argument. Stdin-in-the-remote-string does not help: the string itself is argv.
- `scripts/plugins/ldap.sh:774`: `printf -v put_cmd 'vault kv put secret/%s username=%q password=%q dn=%q' … "$user_password" …`
  then `_vault_exec "$vault_ns" "$put_cmd"` — the user password is in the command string → argv.

**Three adjacent faults the rewrite also fixes** (found reading the code; the full-function rewrite for stdin resolves them):
- **A refused write reports success** (declared wanted difference). `_secret_backend_vault_put` ends
  `_no_trace _vault_exec … | grep -v "vault kv put"`, so the exit status is grep's, not the Vault write's; a permission-denied
  write (exit 2, stderr filtered) returns 0. `ldap.sh:775` and `activedirectory.sh` trust that status.
- **`set -x` leaks the value.** `_no_trace` wraps only the final exec. Before it, tracing is live while the password is read from
  Vault, generated, checked, assigned and passed on, and bash prints the expanded arguments on every call line.
- **`AD_BIND_PASSWORD` is exported** (`scripts/etc/ad/vars.sh:27`), so `jq` and `kubectl` of the Vault write inherit it.
- **`ldap.sh:362-392` (`_ldap_seed_admin_secret`) leaks both passwords through the environment (Neon B3).** It passes
  `ADMIN_PASS`/`CONFIG_PASS` in `python3`'s env (:363-364) and `export`s unused `LDAP_VAULT_ADMIN_PASSWORD`/
  `LDAP_VAULT_CONFIG_PASSWORD` (:391-392) into every child (`jq`, `kubectl`). Once :420 uses the helper, the `python3 $payload`
  block (:362-390) is dead — REMOVE it and the two `export`s.

**Not in this spec** (see Decomposition): the `-w`/`-s` LDAP tool calls and the `env …=…` sync path (2d-b); SSM (2d-c); the
rotator template Slack URL (2d-d).

Proven offline (as prior batches): run the builder with a `_vault_exec`/`kubectl` stub that logs argv; the current code shows
each secret value in the logged arguments.

## The change

### One helper: `_vault_kv_put_stream <ns> <release> <full path> <key> <value> [<key> <value> …]`

In `scripts/plugins/vault.sh`, beside `_vault_exec_stream`. The values are arguments of a shell FUNCTION: no new process, so not
visible in `ps`. (Rev 4 passed the name of an array; that needed bash 4.3 and a rule against name collisions and gave no more
protection, because filling the array is traced just like a call.) Proven as a prototype on 2026-12-28 (bash 5.3, the real
`_vault_exec_stream`, `_kubectl` replaced): same bytes stored, nothing in arguments, environment or trace; refused write returns
2, missing `jq` 127, failing `mktemp` 1, full disk 1.

```bash
function _vault_kv_put_stream() (
   ns="$1" release="$2" path="$3"
   shift 3
   set +x
   umask 077
   work="$(mktemp -d)" || exit 1
   [[ -n "$work" && -d "$work" ]] || exit 1
   trap 'rm -rf -- "$work"' EXIT
   args=() filter="" i=0
   while (( $# )); do
      [[ $# -ge 2 ]] || exit 1
      printf '%s' "$2" >"$work/v$i" || exit 1
      args+=(--arg "k$i" "$1" --rawfile "v$i" "$work/v$i")
      filter+="${filter:+,}(\$k$i):\$v$i"
      i=$((i+1))
      shift 2
   done
   (( i )) || exit 1
   jq -nc "${args[@]}" "{$filter}" >"$work/payload.json" || exit
   _vault_exec_stream --no-exit --stdin "$ns" "$release" -- vault kv put "$path" - <"$work/payload.json"
)
```

- The body is a subshell `( … )`: its trap, umask, `set +x` and names never reach the caller. (The dispatcher and others set a
  run-wide EXIT trap: `scripts/k3d-manager:52`, `hub_data.sh:167`, `argocd.sh:1365`.)
- Each write of a value is checked: a full disk must not store a cut value. `jq` writes to a file and is checked; it is never
  piped into the stream (with `pipefail` off a missing `jq` would write nothing and return 0).
- `--no-exit` is required: without it `_run_command` calls `_err` and Vault's status is lost. The helper returns that status and
  never calls `_err`. `--stdin` needs no `--pod` (`vault.sh:2483` runs this form).

### Tracing: off around the whole function, not around the write

`_no_trace` (lib-foundation `system.sh`, always loaded) switches tracing off, runs a function, restores tracing and returns the
status, on every return path. Wrap the calls of the functions that hold a password; none of these calls has a secret among its
arguments:

| Call | Becomes |
|---|---|
| `ldap.sh:1133` | `_no_trace _ldap_seed_admin_secret \|\| return 1` |
| `ldap.sh:1134` | `_no_trace _ldap_seed_ldif_secret \|\| return 1` |
| `ldap.sh:1085` | `if ! _no_trace _ldap_import_ldif …` (also hides the `-w`/`-s` values of 2d-b from the trace; those calls stay as they are) |
| `activedirectory.sh:31` | `if ! _no_trace _dirservice_activedirectory_create_credentials …` |
| `directory_service.sh:66` (in `dirservice_create_credentials`) | `_no_trace "$func" "$@"` |

`_err`/`_info`/`_warn` inside still print. **Scope, stated plainly:** the guarantee holds for these five calls. A caller that
passes a password while tracing is on (the deprecated `jenkins.sh:2155`) is not covered.

### The callers

- `_secret_backend_vault_put`: split each `key=value` at the FIRST `=`, call the helper with keys and values, keep its own `_err`
  on failure (so `activedirectory.sh` behaves as today). The `printf '%q'` string and `| grep -v` go. The helper's stdout goes to
  stdout as today; it holds only Vault's own answer.
- `ldap.sh:420`, `:543`, `:774`: call the helper; the heredoc and `printf -v` strings go. `:774` keeps `|| _warn` and the loop
  goes on.
- **`ldap.sh:543` stores one newline more** (its heredoc adds it): pass the value plus one `\n`. The backend path at `:537` does
  not add one: leave that difference.
- `activedirectory.sh:69`: directly before `secret_backend_put`, `export -n AD_BIND_PASSWORD`; directly after it, on success and
  on failure, `export AD_BIND_PASSWORD` again (the deprecated `values-ad-prod.yaml.tmpl` reads it from the environment, so
  `vars.sh` stays as it is).

**Preserve exactly:** the stored secret's keys and byte values (including ldap.sh:543's trailing `\n`), the path, and
non-secret output. Do not change the caller's EXIT trap or umask (hence the subshell).

**Two declared wanted differences** (both fix a latent fault, so new ≠ old on purpose; the comparison tests mark them, not red):
1. **(k3dm point 3)** a value that begins with `@` or is exactly `-` is MISREAD by today's command-string path
   (`vault kv put k=@x` reads a file; `k=-` reads stdin), so today it is stored wrong; the JSON-on-stdin path stores it
   literally and correctly.
2. **(k3dm point 5)** a REFUSED write reports success today (exit status comes from `| grep -v`, not the Vault write); the fix
   makes put succeed exactly when `vault kv put` exits 0, so a refused write now returns non-zero.

## Change V — vault.sh:56 error must not print a value (k3dm point 4)

`scripts/lib/secret_backends/vault.sh:56` errors on an argument that has no `=` and prints the WHOLE argument
(`invalid argument format: $arg`) — which can be a secret value if a caller passes one malformed. Print only its
position/index (e.g. `invalid argument format at position N (expected key=value)`), never its content.

## Guard (Change G)

Files: `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`,
`scripts/tests/bin/test_secret_argv.py`.
- `secret_argv.py:45` (`vault-put`) ALREADY flags the direct `vault kv put … key=%q` form at `ldap.sh:774` (allowlist row
  `0417411e44e4`). Remove ONLY that row once :774 is fixed (Neon MINOR 9). Do NOT touch the two `vault.sh` `safe:` rows at
  lines 69-70 (role writes at `vault.sh:2368,2406` — not secrets).
- Add a rule for a heredoc piped into a Vault write inside a command string: `<<'EOF' | vault kv put`, also `patch` and `write`.
  It needs NO secret-like name: the real builders use `$payload` and `$ldif_content`, which no name pattern matches. Both
  builders have the heredoc start and `vault kv put` on their first line, so the scanner's reading by line is enough. Fixtures:
  both original builders, copied literally (`ldap.sh:420-421`, `:543-545` at `1c6aaf8d`), each must be found.
- After the fix the guard flags nothing in the fixed files. Run `test_secret_argv.py` and a full-repo scan; only the remaining
  `safe:` rows may match.

## Tests

New `scripts/tests/plugins/vault_kv_put_stream.bats`, and any suite that asserts the old command strings (grep first; update it).
Made-up values only. `_vault_exec_stream` and `__vault_exec_kubectl` stay REAL; stub what is below:

- **`kubectl` as a program in PATH** (not only the function `_kubectl`, which would skip the code that reads `--no-exit`): logs
  arguments, environment and stdin, and exits with a status that the test sets.
- **`jq` and `python3` as wrappers in PATH**: log their own arguments and environment, then run the real program. Without this a
  value given to `jq` is not seen.

| # | Test | Red on pre-fix |
|---|---|---|
| T1 | For the Vault WRITES of `_secret_backend_vault_put`, `:420`, `:543`, `:774`: no password in the arguments or environment of the `kubectl` call that has `vault kv put`, nor of any `jq` or `python3` process. LDAP tool calls (`ldapsearch`, `ldapadd`, `ldappasswd`) are left out by name: they are 2d-b | yes |
| T2 | AD: the same with `AD_BIND_PASSWORD` exported; after success and after a failure that returns, the variable is exported again with the same value | yes (environment) |
| T3 | Same bytes: empty value, newline at the end and inside, quotes, `%`, `=`, backslash, non-ASCII: the JSON on stdin, parsed, equals what the old code stored; the payload is one line; `:543` ends with one `\n`, `:537` does not | no (invariant) |
| T4 | `@foo` and `-` are stored literally (wanted difference 1) | yes |
| T5 | Vault refuses (kubectl exits 2): the helper returns EXACTLY 2, prints no `ERROR: failed to execute`; `_secret_backend_vault_put` fails; `:774` warns and the next user is still handled. Each `kubectl` call of the helper is made with `--no-exit` (assert it on `_kubectl`'s arguments in a test of its own) | yes |
| T6 | No container name found: the write still runs without `-c`. Pod missing (kubectl exits 1): non-zero | no (invariant) |
| T7 | `jq` missing or failing, `mktemp` failing, a value file that cannot be written (`ulimit -f 0` with XFSZ ignored), odd number of arguments: non-zero and NO write to Vault. Control: all fine → one write | new code |
| T8 | At the time `jq` runs: the folder is 0700, each file 0600; after success and after each failure the folder is gone | new code |
| T9 | The caller's EXIT trap and umask are the same after the call | no (invariant) |
| T10 | Trace through the real callers: with `set -x`, run the five calls of the table, with existing and with newly generated passwords; stderr holds no password; tracing is on again afterwards, also after a failure. Control: the line of the wrapped call is in the trace | yes |
| T11 | Trace of the helper alone: start it with tracing on; no value in the lines traced INSIDE it (its own call line is the caller's part and is taken out of the comparison) | new code |
| T12 | `vault.sh:56`: an argument without `=`: the message names the position and not the content | yes |
| T13 | Guard: both original builders are found; the whole repository gives only the listed rows | yes |

## Mutants (verifier)

- N1 restore the `key=value` command string in the backend → T1.
- N2 restore `ldap.sh:774`'s `password=%q` string → T1.
- N3 give a value to `jq` with `--arg` → T1 (`jq` wrapper).
- N4 remove `umask 077` → T8.
- N5 `jq -n` without `-c` → T3 (one line).
- N6 function body `{ … }` in place of `( … )` → T9.
- N7 drop the newline of `:543` → T3.
- N8 put `| grep -v` back behind the write → T5.
- N9 remove `set +x` in the helper → T11.
- N10 omit `--no-exit` → T5.
- N11 pipe `jq` into the stream → T7.
- N12 remove `|| exit 1` behind the `printf` of a value → T7.
- N13 restore the `python3` payload block, or one of the two `export`s → T1 (`python3` wrapper, environment).
- N14 remove `_no_trace` at each of the five calls, one at a time → T10.
- N15 remove `export -n`; and, separately, the `export` after it → T2.

## Files

| File | Change |
|---|---|
| `scripts/plugins/vault.sh` | new `_vault_kv_put_stream` |
| `scripts/lib/secret_backends/vault.sh` | `_secret_backend_vault_put` calls the helper; `:56` names the position |
| `scripts/plugins/ldap.sh` | `:420`, `:543`, `:774` call the helper; `_no_trace` at `:1085`, `:1133`, `:1134`; remove the `python3` payload block (`:362-390`) and the two password `export`s (`:391-392`); delete the dead `_enable_vault_ldap_connection` |
| `scripts/lib/dirservices/activedirectory.sh` | `_no_trace` at `:31`; `export -n` / `export` around `:69` |
| `scripts/lib/directory_service.sh` | `_no_trace` in `dirservice_create_credentials` |
| `scripts/tests/plugins/vault_kv_put_stream.bats` (new), `scripts/tests/lib/dirservices_activedirectory.bats`, and any suite asserting the old strings | the tests above |
| `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`, `scripts/tests/bin/test_secret_argv.py` | the heredoc rule; remove ONLY row `0417411e44e4`; keep the two `vault.sh` `safe:` rows |

## Contract readers

- `secret_backend_put` interface: args in are unchanged; the stored keys/values are byte-identical. The EXIT STATUS changes in
  one declared way — a refused write now returns non-zero instead of 0 (2nd wanted difference). Grep every `secret_backend_put`/
  `_secret_backend_vault_put` caller (`activedirectory.sh:69`, the ldap sites, `jenkins.sh:2155`) and confirm two things: none
  passes a value the new JSON path would mangle (empty, newline, `=`, `%`), AND none depends on the old "refused write returns
  0" behaviour — `ldap.sh:405` and `activedirectory.sh:69` trust the exit status, so they now see a real failure (an
  improvement; confirm they handle non-zero).
- `_vault_exec_stream` and `__vault_exec_kubectl` are reused unchanged; the fix only passes `--no-exit` and feeds stdin.
- `scripts/lib/secret_backend.sh` is NOT changed: its caller already has tracing off.
- `AD_BIND_PASSWORD` (writer: `scripts/etc/ad/vars.sh:27`): readers `activedirectory.sh:57,71,175,202,255` read the shell variable;
  `scripts/etc/jenkins/values-ad-prod.yaml.tmpl:131,138` reads the environment, which is the same again after the write.
- `_no_trace` (lib-foundation): used, not changed.
- DEAD-CODE deletions — confirm zero callers at build time (grep `scripts/` + `bin/`, including any dynamic/plugin dispatch):
  `_enable_vault_ldap_connection` (`ldap.sh:55-68`) and the `python3 $payload` block / `LDAP_VAULT_*_PASSWORD` exports in
  `_ldap_seed_admin_secret` (`ldap.sh:362-392`). Nothing reads the two exports (Neon grep). If any reader is found, do not delete
  — repair with the helper and report the omission.
## What NOT to do

- Do not change stored keys, values, or paths (except the two declared wanted differences: `@`/`-` values stored literally,
  and a refused write returning non-zero). Key ORDER is not preserved and need not be — KV v2 is an unordered map.
- Do not change the caller's EXIT trap or umask (hence the subshell); do not drop ldap.sh:543's trailing newline.
- Do not change `vars.sh`, `secret_backend.sh` or anything below `scripts/lib/foundation/`.
- Do not pipe `jq` into `_vault_exec_stream` (masks a jq failure with pipefail off); do not omit `--no-exit` (squashes the Vault
  exit code); do not let the helper call `_err` (it must return).
- Do not touch the `-w`/`-s` LDAP tool calls, the `env …=…` sync path, the SSM path, the rotator template, Jenkins, or k3s-oci
  (other specs / excluded).
- Do not put any secret value in a process argument, an environment variable, or a file wider than `0600`.

## Acceptance

```yaml
must:
  - _secret_backend_vault_put and ldap.sh:420/:543/:774 write their secrets to Vault with every value on stdin (JSON, jq --rawfile from 0600 files)
  - the stored secret is byte-identical to the pre-fix code for empty, newline, quote, backslash, non-ASCII and =/%-containing values; ldap.sh:543 keeps its extra newline and :537 has none
  - a value beginning with @ or equal to - is stored literally (wanted difference 1)
  - the helper returns the exact status of the Vault write and never calls _err; the backend keeps its _err on failure; ldap.sh:774 keeps its warning and goes on with the next user (wanted difference 2)
  - tracing is on again after each of the five wrapped calls, on success and on failure
  - AD_BIND_PASSWORD is exported again after the write, on success and on a failure that returns
  - vault.sh:56 names the position of a bad argument
  - _enable_vault_ldap_connection, the python3 payload block and the two password exports in ldap.sh are gone (zero callers confirmed)
  - the guard finds both original heredoc builders of ldap.sh; only allowlist row 0417411e44e4 is removed
must_not:
  - a secret value is in the arguments or environment of the kubectl call that writes to Vault, or of any jq or python3 process of these writes
  - a secret value is in the trace of the five wrapped calls (ldap.sh:1085/:1133/:1134, activedirectory.sh:31, dirservice_create_credentials)
  - a refused write, a missing pod, a missing or failing jq, a failing mktemp or a value file that was not written completely reports success or writes to Vault
  - keys, values or path differ from the pre-fix code, apart from the two wanted differences (key order is not asserted)
  - a value file is wider than 0600, its folder wider than 0700, or the folder stays after the call
  - the caller's EXIT trap or umask changes
  - vault.sh:56 prints the content of the argument
  - the -w/-s LDAP tool calls, the sync env path, SSM, the rotator template or Jenkins are modified
evidence:
  - id: VW-E1
    kind: offline
    proves: all must and must_not, by tests T1-T13 with the real _vault_exec_stream and with kubectl, jq and python3 as logging programs in PATH; no live step needed
    intent: The Vault-backed secret writes on the Mac no longer put passwords on the command line, in a trace, or in a child's environment; the same secret is stored byte for byte; and a Vault write that is refused (or a missing jq) is now reported as a failure instead of a success.
interface:
  - _vault_kv_put_stream NS RELEASE FULL_PATH KEY VALUE [KEY VALUE ...] in scripts/plugins/vault.sh; returns the status of the write
```

## Open questions for the operator — none

Intent approved; the SSM policy is decided and recorded above. The `--stdin`-without-`--pod` point is settled: the pod
defaults to `${release}-0` and `vault.sh:2483` already runs this exact form, so no `--pod`.
