# Mac-side Vault secret writes keep values out of process arguments (bug #2, part a)

**Status:** rev 3, 2026-12-28, written by the security agent (Opus 4.8), placed by Claude after two rounds against the code; review by Neon next
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`
**Priority:** P2, security track, no release.
**Fixes:** `docs/bugs/2026-12-23-more-mac-scripts-put-secrets-in-argv.md` — **part a of a split** (see "Decomposition" below).
**Intent approved:** operator, 2026-12-27 (six-bug handoff "yes").
**Worker:** Luna (`gpt-6-luna`); **Verifier:** seccheck (Opus 4.8). **Live:** operator or Claude only, never the worker.
**Risk:** medium — Vault writes on the deploy path; the stored secret must be byte-identical to today.

## Decomposition of bug #2 (operator-agreed scope, 2026-12-27/28)

The bug names many sites in different idioms and risk tiers. Split so each spec is one idiom and dispatchable on its own:

- **2d-a (THIS spec) — Vault-backed secret writes off argv.** `_secret_backend_vault_put` and ldap.sh's direct `vault kv put`
  command strings → values on stdin via the existing `_vault_exec_stream`. Fixes `activedirectory.sh:69` and the deprecated
  jenkins caller *for free* through the shared backend helper.
- **2d-b (next) — LDAP tool passwords in the pod.** `ldapsearch`/`ldapadd`/`ldappasswd -w/-s` via `kubectl exec`
  (ldap.sh:735-778) and the sync path's `env ADMIN_PASS=… bash -s` (ldap.sh:869-891). Needs pod-side password files
  (`-y`/`-T`); **prove the OpenLDAP image's tools accept them before dispatch.** Higher risk (runs on every `make up` that
  deploys LDAP).
- **2d-c (next) — k3s join token off the Mac's argv.** `ssm.sh:97-101` + `shopping_cart.sh` callers → stdin. The ACG copy is
  accepted risk (below). Small, self-contained.
- **2d-d (tiny) — `ldap-password-rotator.yaml.tmpl` Slack URL off args** (Neon found it in the rotator review). One line; may
  ride with 2d-b.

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

**Two adjacent faults the rewrite also fixes** (k3dm found both reading the code; the full-function rewrite for stdin resolves
them, and both are declared wanted differences and red-on-pre-fix tested):
- **A refused write reports success.** `_secret_backend_vault_put` ends `_no_trace _vault_exec … | grep -v "vault kv put"`, so
  the exit status is grep's, not the Vault write's; a permission-denied write (exit 2, stderr filtered) returns 0.
  `ldap.sh:405` and `activedirectory.sh:69` trust that status.
- **`set -x` leaks the value.** `_no_trace` wraps only the final exec; the loop that builds `$cmd` runs with tracing live, so
  under `set -x` the value is printed about five times as the command is assembled.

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

Proposed `_vault_kv_put_stream`:
- **Values by name, never on a traced line (k3dm point 6).** Function call `_vault_kv_put_stream "$ns" "$release" "$path" kvname`
  passes the NAME of a caller-populated associative array (`local -A kvname=([k0]=…)`), not the values — so the call line under
  `set -x` shows no secret. The helper's FIRST executable line saves `$-` and does `set +x`, and the caller disables tracing
  before it populates the array and restores after the helper returns. Net: no secret value on any `set -x`-traced line. The
  helper reads values via a nameref (`local -n _kv="$4"`).
- **Subshell for umask/trap (k3dm point 1, kept).** These are FUNCTIONS in sourced files, so a bare `umask 077`/`trap … EXIT`
  would replace the caller's; the dispatcher (`scripts/k3d-manager:52`) and others (`hub_data.sh:167`, `argocd.sh:1365`) set a
  run-wide EXIT trap and umask. The helper does its file work in a subshell:
  `( set +x; umask 077; work="$(mktemp -d)" || exit 1; trap 'rm -rf "$work"' EXIT; … | _vault_exec_stream … )` — caller's trap
  and umask untouched.
- **Build the JSON off argv.** Keys are non-secret (`jq --arg`); each secret **value** goes to a `0600` file with the `printf`
  *builtin* (no child process, so no argv), read into jq with `--rawfile`: `jq -nc --arg k0 "$k0" --rawfile v0 "$work/v0" …
  '{($k0):$v0, …}'`. No secret value reaches any process's argv or env.
- **Write, and return the writer's status (k3dm point 5, a SECOND wanted difference).** `… | _vault_exec_stream --stdin
  "$ns" "$release" -- vault kv put "$full_path" -`. `--stdin` works WITHOUT `--pod` (pod defaults to `${release}-0`;
  `vault.sh:2483` runs this exact form). The helper must return the exit status of the **Vault write**, never a pipe's: today
  `_secret_backend_vault_put` ends `_no_trace _vault_exec … | grep -v "vault kv put"`, so the status is grep's and a REFUSED
  write (permission denied, exit 2 with filtered stderr) reports success (0). The fix returns `_vault_exec_stream`'s own status
  (`--no-exit` + capture, or `PIPESTATUS[0]`/a process-substitution filter — not a status-swallowing pipe). This is the second
  declared wanted difference: put succeeds exactly when `vault kv put` exits 0. (`ldap.sh:405` and `activedirectory.sh:69`
  trust this answer, so it must be right.)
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
- Add a rule for a **`vault kv put … key=value`** command *string* where the value is a shell expansion of a secret-named var
  (`_SECRET_WORD` in the var), and for `printf … 'vault kv put … password=%q …'` builders.
- Remove this bug's allowlist rows for `vault.sh`/`ldap.sh` once fixed. After the fix the guard flags nothing in these files.
- Run `test_secret_argv.py` and a full-repo scan; only already-allowlisted benign matches may remain.

## Tests

New file `scripts/tests/plugins/vault_kv_put_stream.bats`. No existing suite asserts the old command strings (grep 2026-12-28); if one
turns red, stop and say so.
- Stub `_vault_exec`/`_vault_exec_stream`/`kubectl`/`jq` to log argv **and** env and the **mode of any file read**; drive
  `_secret_backend_vault_put` and the three ldap.sh sites.
- `assert_not_in_args` (and not-in-env) every secret value: AD bind password, ldap user password, any `key=value` value.
- **Decoded-bytes:** with empty, newline, quote, and `%`/`=`-containing values, the JSON piped to `vault kv put … -` is
  byte-identical to what the pre-fix command stored (prove via a fake `vault` that echoes its stdin/args).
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
- **Refused write fails (k3dm point 5, 2nd wanted difference):** stub `_vault_exec_stream` so the Vault write exits non-zero
  (e.g. prints `permission denied (403)` and returns 2); assert `_secret_backend_vault_put` (and the ldap sites) return
  non-zero. Positive control: a write that exits 0 returns 0. Run the harness WITHOUT `pipefail` set, since that is where
  today's bug hides (the pipe to `grep` returns 0). Red on pre-fix: today's code returns 0 for the refused write.
- **No value in a `set -x` trace (k3dm point 6):** with `set -x` active, drive each of the four sites through their normal
  call path (via `_no_trace`/the helper); capture stderr; assert no secret value appears. Positive control: a non-secret key
  name is allowed to appear. Red on pre-fix: today the command-building loop prints the value about five times.
- **Red on pre-fix:** every `assert_not_in_args`, the decoded-bytes check, the refused-write check and the trace check fail on
  current code. (The caller-trap/umask check is an INVARIANT — green on pre-fix, which sets no trap/umask, and green on the
  correct subshell fix; caught only by mutant N6.)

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
- N9: remove the helper's leading `set +x` (or populate the value array with tracing on) → the no-value-in-trace check goes red.

## Files

| File | Change |
|---|---|
| `scripts/plugins/vault.sh` | NEW `_vault_kv_put_stream` beside `_vault_exec_stream`: `set +x` first; subshell for umask/trap; values by nameref (none on a traced line); JSON off argv to `$work` 0600 files via the `printf` builtin + `jq -nc --rawfile`; pipe to `_vault_exec_stream --stdin "$ns" "$release" -- vault kv put "$path" -`; RETURN the Vault write's exit status (not a pipe's). The one place N4/N6/N8/N9 and the mode check guard |
| `scripts/lib/secret_backends/vault.sh` | `_secret_backend_vault_put`: populate a nameref kv array (tracing off) and call `_vault_kv_put_stream`; drop the `printf '%q'` command string AND the status-swallowing `| grep -v "vault kv put"`. L56: error names the argument position, not its content |
| `scripts/plugins/ldap.sh` | `:420`, `:543`, `:774`: call `_vault_kv_put_stream`; remove the heredoc / `printf -v` command strings; :543 passes value + `\n` for byte-identity |
| `scripts/tests/plugins/vault_kv_put_stream.bats` | new: the tests above |
| `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`, `scripts/tests/bin/test_secret_argv.py` | the `vault kv put key=value` rule; remove this bug's rows; its own tests |

## Contract readers

- `secret_backend_put` interface: args in are unchanged; the stored keys/values are byte-identical. The EXIT STATUS changes in
  one declared way — a refused write now returns non-zero instead of 0 (2nd wanted difference). Grep every `secret_backend_put`/
  `_secret_backend_vault_put` caller (`activedirectory.sh:69`, the ldap sites, `jenkins.sh:2155`) and confirm two things: none
  passes a value the new JSON path would mangle (empty, newline, `=`, `%`), AND none depends on the old "refused write returns
  0" behaviour — `ldap.sh:405` and `activedirectory.sh:69` trust the exit status, so they now see a real failure (an
  improvement; confirm they handle non-zero).
- `_vault_exec_stream` is read-only reused; no change to it.
- `scripts/plugins/vault.sh` gains `_vault_kv_put_stream` (NOT "no change" — it now holds the shared helper). `$work` is a
  local temp dir, `0700`, `0600` files, removed by the subshell's EXIT trap.

## What NOT to do

- Do not change stored keys, values, paths, or order (except the two declared wanted differences: `@`/`-` values stored
  literally, and a refused write returning non-zero).
- Do not change the caller's EXIT trap or umask (hence the subshell); do not drop ldap.sh:543's trailing newline.
- Do not touch the `-w`/`-s` LDAP tool calls, the `env …=…` sync path, the SSM path, the rotator template, Jenkins, or k3s-oci
  (other specs / excluded).
- Do not put any secret value in a process argument, an environment variable, or a file wider than `0600`.

## Acceptance

```yaml
must:
  - _secret_backend_vault_put and ldap.sh:420/:543/:774 write their secrets to Vault with every value delivered on stdin (JSON via jq --rawfile from 0600 files), never as a process argument or env var
  - the stored secret is byte-identical to the pre-fix code for empty, newline, quote and =/%-containing values (and ldap.sh:543 keeps its trailing newline)
  - a value beginning with @ or equal to - is stored literally (wanted difference 1; pre-fix misreads it as a file/stdin ref)
  - put returns the Vault write's exit status: 0 only when vault kv put exits 0, non-zero on a refused write (wanted difference 2)
  - with set -x active, no secret value appears in the trace of any of the four sites (set +x first in the one shared helper; values never on a traced line)
  - the caller's EXIT trap and umask are unchanged after the call (the temp-dir block is a subshell)
  - vault.sh:56's invalid-argument error names the position, not the argument's content
  - activedirectory.sh:69 and the backend-put callers keep working (same args in, byte-identical store; they now see a real failure on a refused write)
  - the guard flags a reintroduced vault-kv-put-in-argv and nothing in the fixed files
must_not:
  - any stub (vault, kubectl, jq, _vault_exec_stream) sees a secret value in its argv or env
  - a secret value appears in a set -x trace (stderr) of any site
  - a refused Vault write reports success (returns 0)
  - the stored secret changes in keys, values, path or order versus current code (other than the two declared wanted differences)
  - a secret value lands in an env var or a file wider than 0600, or $work wider than 0700
  - the helper changes the caller's EXIT trap or umask
  - the -w/-s LDAP tool calls, the sync env path, SSM, the rotator template, or Jenkins are modified
evidence:
  - id: VW-E1
    kind: offline
    proves: all must and must_not (no live step needed — the stored bytes are checked against a fake vault that echoes stdin), via argv+env+mode logging stubs, decoded-byte checks, a refused-write stub (exit status), and a set -x trace capture
    intent: The Vault-backed secret writes on the Mac no longer put passwords on the command line or into a trace; the same secret is stored byte for byte; and a Vault write that is refused is now reported as a failure instead of a success.
interface:
  - scripts/plugins/vault.sh (new _vault_kv_put_stream helper), scripts/lib/secret_backends/vault.sh, scripts/plugins/ldap.sh (3 sites), the guard files, the new bats suite
```

## Open questions for the operator — none

Intent approved; the SSM policy is decided and recorded above. The `--stdin`-without-`--pod` point is settled: the pod
defaults to `${release}-0` and `vault.sh:2483` already runs this exact form, so no `--pod`.
