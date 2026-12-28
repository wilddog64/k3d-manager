# Mac-side Vault secret writes keep values out of process arguments (bug #2, part a)

**Status:** rev 4, 2026-12-28, written by the security agent (Opus 4.8); the review of rev 3 by Neon (4 blockers, 3 major, 2 minor, checked by Claude) is worked in; second and last review by Astra 6.3 next, then the build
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
  (ldap.sh:735-778) and the sync path's `env ADMIN_PASS=… bash -s` (ldap.sh:869-891). Needs pod-side password files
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
- **`set -x` leaks the value.** `_no_trace` wraps only the final exec; the loop that builds `$cmd` runs with tracing live, so
  under `set -x` the value is printed several times as the command is assembled — and bash prints the value on the CALL line
  too (B2).
- **`ldap.sh:362-392` (`_ldap_seed_admin_secret`) leaks both passwords through the environment (Neon B3).** It passes
  `ADMIN_PASS`/`CONFIG_PASS` in `python3`'s env (:363-364) and `export`s unused `LDAP_VAULT_ADMIN_PASSWORD`/
  `LDAP_VAULT_CONFIG_PASSWORD` (:391-392) into every child (`jq`, `kubectl`). Once :420 uses the helper, the `python3 $payload`
  block (:362-390) is dead — REMOVE it and the two `export`s.

**Not in this spec** (see Decomposition): the `-w`/`-s` LDAP tool calls and the `env …=…` sync path (2d-b); SSM (2d-c); the
rotator template Slack URL (2d-d).

Proven offline (as prior batches): run the builder with a `_vault_exec`/`kubectl` stub that logs argv; the current code shows
each secret value in the logged arguments.

## The idiom (reuse the proven `_vault_exec_stream` + the #1 temp-dir discipline)

`_vault_exec_stream` (vault.sh:165) already pipes stdin into the remote `kubectl exec -i`; the repo uses it as
`printf … | _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- vault … -` (e.g. vault.sh:637, :1801,
:1969). `vault kv put <path> -` reads the whole secret as a JSON object from stdin. So:

### ONE shared helper (k3dm point 7), not four copies

All four sites (`_secret_backend_vault_put` and ldap.sh:420/:543/:774) need the same thing: write a KV secret with every value
on stdin, trace-safe, succeeding only when the write did. Put it in ONE function beside `_vault_exec_stream` in
`scripts/plugins/vault.sh` (the backend already `source`s this plugin at `secret_backends/vault.sh:17`; the ldap plugin loads
it too). So the subshell, the `set +x`, the temp-dir discipline, the mode and the exit-status handling live in ONE place, and
the mutants and the mode check guard ONE place.

Proposed `_vault_kv_put_stream "$ns" "$release" "$path" <arrayname>`:
- **Values by name + trace OFF before the secret is expanded (B2, Neon).** The call passes the NAME of a caller-populated
  associative array, not the values. But `set -x` prints a call line's EXPANDED args BEFORE the callee runs (verified bash 5.3:
  `_no_trace echo "pw=$s"` prints `pw=SECRET`), so the callee's own `set +x` cannot hide a value the CALLER already expanded.
  Therefore every site that holds a secret — the four call sites AND `secret_backend_put` (`secret_backend.sh:62`,
  `"$func" "$@"`) — saves `$-` and `set +x` BEFORE the secret is expanded (before it fills the array / before the dispatch) and
  restores after. The array NAME carries no secret, so the `_vault_kv_put_stream … <name>` line is safe. **Scope, stated plainly
  (Neon B2):** the trace guarantee covers these sites; a caller outside this spec that expands a secret with `set -x` on is NOT
  covered — Acceptance says so.
- **Nameref, collision-safe (B4, Neon).** `local -n _kv="$4"` breaks with `circular name reference` if the caller's array is
  named `_kv`, and silently SHADOWS the caller's array if its name matches any helper local (`work`, `ns`, `release`, `path`).
  Prefix every helper local with `__vkps_` (`__vkps_ns`, `__vkps_work`, `local -n __vkps_kv="$4"`) and REFUSE (`return 1`) an
  array name matching `__vkps_*`.
- **Subshell for umask/trap (kept).** These are FUNCTIONS in sourced files, so a bare `umask 077`/`trap … EXIT` would replace
  the caller's; the dispatcher (`scripts/k3d-manager:52`) and others (`hub_data.sh:167`, `argocd.sh:1365`) set a run-wide EXIT
  trap and umask. The helper does its file work in a subshell: `( set +x; umask 077; __vkps_work="$(mktemp -d)" || exit 1;
  trap 'rm -rf "$__vkps_work"' EXIT; … )` — caller's trap and umask untouched.
- **Build the JSON to a FILE, checking jq (B1, Neon).** Keys are non-secret (`jq --arg`); each secret value goes to a `0600`
  `$__vkps_work` file via the `printf` *builtin* (no child, no argv), read with `--rawfile`. Write the JSON to a file and CHECK
  jq's status — do NOT pipe jq into the stream (with `pipefail` off, a missing/failing `jq` would be masked and the stream would
  run on empty stdin, returning 0): `jq -nc --arg k0 "$k0" --rawfile v0 "$__vkps_work/v0" … '{($k0):$v0,…}' >
  "$__vkps_work/payload.json" || return $?`. `-nc` keeps it compact and single-line.
- **Write with `--no-exit`, RETURN the Vault status (B1 + point 5; 2nd wanted difference).**
  `_vault_exec_stream --no-exit --stdin "$ns" "$release" -- vault kv put "$full_path" - < "$__vkps_work/payload.json"`; capture
  and RETURN its exit status; the helper NEVER calls `_err`. The `--no-exit` is REQUIRED: without it `_run_command` calls `_err`
  (`exit 1`) on a refused write or pod-not-found, squashing Vault's real code (e.g. 2) to 1 and injecting `ERROR: failed to
  execute …` into the captured stdout (inside `__vault_exec_kubectl`'s `output=$(…)`). `--stdin` needs no `--pod` (pod
  defaults to `${release}-0`; `vault.sh:2483`). Put succeeds exactly when the Vault write exits 0 — today `| grep -v` returns
  grep's 0, so a refused write (exit 2, stderr filtered) reports success. `ldap.sh:775` and `activedirectory.sh` depend on this.
- **ldap.sh:420/:543/:774:** call the same helper; the heredoc/`printf -v` command strings go away.
  **ldap.sh:543 byte-identity (k3dm point 2):** today :543 is `vault kv put <path> key=-` fed by a heredoc
  (`cat <<'EOF' … %s\nEOF`), so the heredoc adds ONE trailing newline and the stored value today is `<value>\n`. To be
  byte-identical, the rawfile for THAT site must hold the value plus one `\n`. Preserve it and test it — do NOT silently drop
  the newline; if that trailing `\n` is unwanted it is a separate bug, not this spec. (:420 sends a JSON object, so a trailing
  newline after it changes nothing.)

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
- Add a rule the current `vault-put` misses: a **heredoc / multi-line `vault kv put … -`** builder (`printf -v script
  "cat <<'EOF' | vault kv put %s -\n%s\nEOF"`) whose body is a secret-named expansion — this is the `ldap.sh:420/:543` shape,
  which the direct-form rule does not catch.
- After the fix the guard flags nothing in the fixed files. Run `test_secret_argv.py` and a full-repo scan; only the remaining
  `safe:` rows may match.

## Tests

`scripts/tests/plugins/vault_kv_put_stream.bats` (new), plus any existing suite that asserts the old command
strings (grep first; update, do not leave red).
- **Stub `_kubectl`, keep `_vault_exec_stream` and `__vault_exec_kubectl` REAL (Neon MAJOR 7).** Stubbing `_vault_exec_stream`
  itself would hide a missing `--no-exit`, a wrong flag order, or an argv/env leak inside it. The stub `_kubectl` logs argv,
  env, and the stdin it receives; drive `_secret_backend_vault_put`, the three ldap.sh sites, and `_ldap_seed_admin_secret`.
- `assert_not_in_args` and NOT-in-env every secret value (AD bind password, ldap user/config/admin passwords, any value),
  across `_kubectl`'s argv AND its environment (catches B3's exported `LDAP_VAULT_*_PASSWORD` / python env).
- **Failure paths with `pipefail` off (Neon B1, MAJOR 7):** (a) missing/failing `jq` → the helper returns non-zero and writes
  nothing (positive control: present jq succeeds); (b) a refused Vault write (`_kubectl` stub exits 2) → the helper returns
  non-zero, NOT 0, and does not `_err`/exit; (c) pod-not-found (empty container) → non-zero; (d) failing `mktemp` → non-zero,
  no `rm -rf ""`.
- **Decoded-bytes (Neon MAJOR 6):** with empty, newline, quote, `%`/`=`/backslash/non-ASCII values, assert BOTH (i) the parsed
  JSON stored equals the pre-fix value, AND (ii) the payload fed to `vault kv put … -` is a single compact line (so N5
  pretty-print is caught by the single-line check, not by key order). Prove via a `_kubectl` stub that echoes the stdin it got.
- **Mode:** each `$work` file is `0600`, `$work` is `0700`, at the moment jq reads it; `$work` removed on every exit.
- **Caller trap/umask preserved (k3dm point 1):** call `_secret_backend_vault_put` from a wrapper that sets its own
  `trap 'echo CALLER_TRAP' EXIT` and a known `umask`; after the call assert the wrapper's EXIT trap and umask are unchanged
  (the subshell did not leak).
- **ldap.sh:543 trailing newline:** the decoded bytes for the :543 site equal `<value>\n` (not `<value>`), matching pre-fix.
- **`@`/`-` values (the wanted difference, k3dm point 3):** with a value `@foo` and a value `-`, assert the NEW code stores
  them literally, and that this DIFFERS from the pre-fix code — the positive proof of the fix, marked as the one wanted
  difference so the old-vs-new comparison is green.
- **vault.sh:56 (k3dm point 4):** call with a bare no-`=` argument that is a secret-shaped value; assert the error names a
  position and does NOT contain the value.
- **Nameref collision-safe (Neon B4):** call the helper from a caller whose array is named `_kv`, then one named `work`/`ns`;
  assert the helper either reads the two keys correctly (prefixed locals) or refuses with a non-zero return — never silently
  stores 0/1 keys. Red on pre-fix of the fix: an un-prefixed `local -n _kv` mis-reads.
- **Helper returns, never exits (Neon MINOR 8):** the helper returns non-zero on failure and does NOT `_err`/exit; drive the
  `ldap.sh:775` path and assert its `|| _warn` runs and the user loop continues (a stub user after a failing one is still
  processed).
- **No value in a `set -x` trace, through the REAL callers (Neon B2):** with `set -x` active, drive each real call site
  (`activedirectory.sh:69-73`, the `ldap.sh` sites, and `secret_backend_put` at `secret_backend.sh:62`) — NOT a hand-rolled
  `_no_trace` wrapper, which would hide the call-line leak; capture stderr; assert no secret value appears. Positive control: a
  non-secret key name may appear. Red on pre-fix: today the value prints on the call line and as the command is built.
- **Red on pre-fix:** every `assert_not_in_args`/not-in-env, the decoded-bytes check, the refused-write/jq-failure checks and
  the trace check fail on current code. (The caller-trap/umask check is an INVARIANT — green on pre-fix, which sets no
  trap/umask, and green on the correct subshell fix; caught only by mutant N6.)

## Mutants (verifier)

- N1: restore the `vault kv put key=value` command string in `_secret_backend_vault_put` → secret back in argv → test red.
- N2: restore ldap.sh:774's `password=%q` builder → test red.
- N3: `jq -n` (drop `--rawfile`, inline the value) → secret in jq argv → not-in-args red.
- N4: write a `$work` file under `umask 022` / mode `0644` → mode check red.
- N5: bare `jq -n` without `-c` (pretty-print) → decoded-bytes red (stdin JSON differs).
- N6: remove the subshell (bare `umask 077; trap … EXIT` in the function body) → the caller-trap/umask check goes red.
- N7: drop ldap.sh:543's trailing `\n` from the rawfile → the :543 decoded-bytes check goes red.
- N8: return the pipe's status instead of the writer's (reinstate `… | grep -v "vault kv put"` as the final command) → the
  refused-write check goes red (a failed write reports success).
- N9: remove the helper's leading `set +x` → the no-value-in-trace check goes red (helper-body leak).
- N10: omit `--no-exit` on `_vault_exec_stream` → refused-write / pod-not-found check goes red (`_err` squashes the code to 1
  and injects ERROR text into captured stdout).
- N11: pipe `jq … | _vault_exec_stream …` instead of writing to a file and checking `|| return` → the missing/failing-jq check
  goes red (returns 0 with empty stdin, pipefail off).
- N12: drop the `__vkps_` prefix (`local -n _kv="$4"`) → the nameref-collision check goes red.
- N13: restore `ldap.sh:362-392`'s `python3` env payload / the `export`s → the not-in-env check goes red (passwords in a
  child's environment).
- N14: remove a caller's `set +x` (or `secret_backend.sh:62`'s) before the secret is expanded → the real-caller trace check
  goes red (call-line leak).

## Files

| File | Change |
|---|---|
| `scripts/plugins/vault.sh` | NEW `_vault_kv_put_stream`: `set +x` first; `__vkps_`-prefixed locals + reject a colliding array name; subshell for umask/trap; values to `$__vkps_work` 0600 files via the `printf` builtin; `jq -nc --rawfile … > payload.json || return`; `_vault_exec_stream --no-exit --stdin … -- vault kv put "$path" - < payload.json`; RETURN the write's status, never `_err`. N4/N6/N8/N9/N10/N11/N12 guard this one place |
| `scripts/lib/secret_backends/vault.sh` | `_secret_backend_vault_put`: `set +x` before expanding values into the nameref array, call `_vault_kv_put_stream`, restore `$-`; drop the `printf '%q'` command string and the status-swallowing `| grep -v`; it keeps its own `_err`-on-failure (so `activedirectory.sh` behaviour is unchanged), fed by the helper's real return. L56: error names the argument position, not its content |
| `scripts/lib/secret_backend.sh` | `secret_backend_put` (L62, `"$func" "$@"`): `set +x` before the dispatch so the value is not traced on that line; restore after |
| `scripts/plugins/ldap.sh` | `:420`, `:543`, `:774`: `set +x` before expanding the value, call `_vault_kv_put_stream`, restore; remove the heredoc / `printf -v` strings; `:543` passes value + `\n`. Remove the dead `python3 $payload` block and the two `export`s at `:362-392` (B3). DELETE dead `_enable_vault_ldap_connection` (`:55-68`, `bindpass=` in argv) after confirming zero callers |
| `scripts/tests/plugins/vault_kv_put_stream.bats` (new) + any suite asserting the old strings | the tests above |
| `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`, `scripts/tests/bin/test_secret_argv.py` | add the heredoc `vault kv put … -` builder rule; remove ONLY allowlist row `0417411e44e4` (`ldap.sh:774`); keep the two `vault.sh` `safe:` rows; its own tests |

## Contract readers

- `secret_backend_put` interface: args in are unchanged; the stored keys/values are byte-identical. The EXIT STATUS changes in
  one declared way — a refused write now returns non-zero instead of 0 (2nd wanted difference). Grep every `secret_backend_put`/
  `_secret_backend_vault_put` caller (`activedirectory.sh:69`, the ldap sites, `jenkins.sh:2155`) and confirm two things: none
  passes a value the new JSON path would mangle (empty, newline, `=`, `%`), AND none depends on the old "refused write returns
  0" behaviour — `ldap.sh:405` and `activedirectory.sh:69` trust the exit status, so they now see a real failure (an
  improvement; confirm they handle non-zero).
- `_vault_exec_stream` and `__vault_exec_kubectl` are reused unchanged; the fix only passes `--no-exit` and feeds stdin.
- `secret_backend.sh:62` (`secret_backend_put`) is now trace-aware (`set +x` before `"$func" "$@"`); confirm no other dispatch
  path relies on tracing being on there.
- DEAD-CODE deletions — confirm zero callers at build time (grep `scripts/` + `bin/`, including any dynamic/plugin dispatch):
  `_enable_vault_ldap_connection` (`ldap.sh:55-68`) and the `python3 $payload` block / `LDAP_VAULT_*_PASSWORD` exports in
  `_ldap_seed_admin_secret` (`ldap.sh:362-392`). Nothing reads the two exports (Neon grep). If any reader is found, do not delete
  — repair with the helper and report the omission.
- `scripts/plugins/vault.sh` gains `_vault_kv_put_stream` (NOT "no change" — it now holds the shared helper). `$__vkps_work` is a
  local temp dir, `0700`, `0600` files, removed by the subshell's EXIT trap.

## What NOT to do

- Do not change stored keys, values, or paths (except the two declared wanted differences: `@`/`-` values stored literally,
  and a refused write returning non-zero). Key ORDER is not preserved and need not be — KV v2 is an unordered map.
- Do not change the caller's EXIT trap or umask (hence the subshell); do not drop ldap.sh:543's trailing newline.
- Do not pipe `jq` into `_vault_exec_stream` (masks a jq failure with pipefail off); do not omit `--no-exit` (squashes the Vault
  exit code); do not let the helper call `_err` (it must return).
- Do not touch the `-w`/`-s` LDAP tool calls, the `env …=…` sync path, the SSM path, the rotator template, Jenkins, or k3s-oci
  (other specs / excluded).
- Do not put any secret value in a process argument, an environment variable, or a file wider than `0600`.

## Acceptance

```yaml
must:
  - _secret_backend_vault_put and ldap.sh:420/:543/:774 write their secrets to Vault with every value delivered on stdin (JSON via jq --rawfile from 0600 files), never as a process argument or env var
  - the stored secret is byte-identical to the pre-fix code for empty, newline, quote and =/%-containing values (and ldap.sh:543 keeps its trailing newline)
  - a value beginning with @ or equal to - is stored literally (wanted difference 1; pre-fix misreads it as a file/stdin ref)
  - the helper returns the Vault write's exit status (0 only when vault kv put exits 0, non-zero on a refused write / pod-not-found / failing jq) and never calls _err (wanted difference 2); it uses --no-exit and writes JSON to a file, never pipes jq into the stream
  - with set -x active, no secret value appears in the trace of the four sites AND secret_backend.sh:62 (each disables tracing before the value is expanded); the guarantee is scoped to these sites
  - the helper's locals are __vkps_-prefixed and it refuses a colliding array name, so a caller array named _kv/work/ns/etc. cannot break or shadow it
  - the caller's EXIT trap and umask are unchanged after the call (the temp-dir block is a subshell)
  - vault.sh:56's invalid-argument error names the position, not the argument's content
  - activedirectory.sh:69 and the backend-put callers keep working (same args in, byte-identical store; _secret_backend_vault_put keeps its _err-on-failure; ldap.sh:775 keeps its || _warn via the helper's return)
  - the dead _enable_vault_ldap_connection and the ldap.sh:362-392 python/export block are removed (zero callers confirmed); no password reaches a child's environment
  - the guard flags a reintroduced heredoc vault-kv-put builder and nothing in the fixed files; only allowlist row 0417411e44e4 is removed
must_not:
  - any stub (_kubectl, real _vault_exec_stream) sees a secret value in its argv or its environment
  - a secret value appears in a set -x trace (stderr) of a covered site (the four sites or secret_backend.sh:62)
  - a refused Vault write, a pod-not-found, or a missing/failing jq reports success (returns 0)
  - the stored secret changes in keys, values or path versus current code (other than the two declared wanted differences); key order is NOT asserted
  - a secret value lands in an env var or a file wider than 0600, or $__vkps_work wider than 0700
  - the helper calls _err/exit, or changes the caller's EXIT trap or umask, or a colliding array name silently mis-stores
  - the -w/-s LDAP tool calls, the sync env path, SSM, the rotator template, or Jenkins are modified
evidence:
  - id: VW-E1
    kind: offline
    proves: all must and must_not (no live step needed — stored bytes checked against a _kubectl stub that echoes stdin, with _vault_exec_stream real), via argv+env+mode logging, parsed-JSON + single-line checks, failure stubs (refused write, pod-not-found, missing/failing jq, failing mktemp, with pipefail off), a nameref-collision case, and a set -x trace capture through the real callers
    intent: The Vault-backed secret writes on the Mac no longer put passwords on the command line, in a trace, or in a child's environment; the same secret is stored byte for byte; and a Vault write that is refused (or a missing jq) is now reported as a failure instead of a success.
interface:
  - scripts/plugins/vault.sh (new _vault_kv_put_stream), scripts/lib/secret_backends/vault.sh, scripts/lib/secret_backend.sh (L62 trace), scripts/plugins/ldap.sh (3 sites + 2 deletions), the guard files, the new bats suite
```

## Open questions for the operator — none

Intent approved; the SSM policy is decided and recorded above. The `--stdin`-without-`--pod` point is settled: the pod
defaults to `${release}-0` and `vault.sh:2483` already runs this exact form, so no `--pod`.
