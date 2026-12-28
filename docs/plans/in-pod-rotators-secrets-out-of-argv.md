# In-pod credential-rotators and notify.sh keep secrets out of process arguments

**Status:** READY, rev 2, 2026-12-27 (written by the security agent, Opus 4.8; eight points of Claude worked in); Neon's review next, then Luna
**Intent approval words:** "approved" (operator, 2026-12-27, to the intent card of the security agent)
**Priority:** P2, security track, no release.
**Fixes:** `docs/bugs/2026-12-21-in-pod-scripts-put-secrets-in-argv.md`
**Fixes note:** the live rotators (grafana, keycloak, argocd) and `notify.sh`. The deprecated Jenkins `cert-rotator.sh` is
EXCLUDED (disabled by default, unsupported) — record in the bug as "not fixed — deprecated".
**Intent approved:** operator, 2026-12-27
**Branch:** `k3d-manager-v1.52.0` (security track, no release slot)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** seccheck (Opus 4.8).
**Live verification:** operator or Claude only — NEVER the worker. k3dm also runs the scripts in the real image
(`alpine/k8s:1.33.13` by digest, no network) when checking, because busybox `sh` differs from macOS `sh`.
**Risk:** medium — live credential-rotation jobs; rotation and rollback behavior must be preserved exactly.

## Defect

In-pod rotator scripts (embedded `args:` shell) and `notify.sh` pass secrets as process arguments, so each secret shows in
the pod's process list and any command/audit log that records argv. **The authoritative site list is the extended guard
(Change G below): after the allowlist rows are removed and the rules widened, every line it flags in the four files is a
site to fix.** The secret kinds and representative sites (code, 2026-12-27):

- SA JWT at each Vault login `-d "$(jq … --arg jwt "$jwt" …)"`: grafana L109, keycloak L75, argocd L112.
- Vault token / Keycloak bearer in `-H "X-Vault-Token: $token"` / `-H "Authorization: Bearer $…"`: grafana L111/L114/L120,
  keycloak L83 and the bearer at the user lookup, forward reset-password L120, rollback reset-password and vault-restore,
  verify. (argocd already uses a header file for its Vault token — keep it.)
- Passwords / hashes in `jq --arg`: keycloak `token_body`, `rollback_body`, `verify_body`, both reset-password bodies, the
  forward and rollback vault bodies (admin + db); grafana restore/set (`$old`/`$new`); argocd restore/set (`$old_password`/`$new`)
  and the bcrypt hash in `kubectl … patch -p "$(jq … --arg p "$old_bcrypt"/"$new_bcrypt" …)"` (L124/L136).
- **Slack webhook URL (a credential) in argv** — missed in rev 1: all three rotators `curl … -X POST "$slack_url"` and
  `grep -Fq -- "$slack_url" "$slack_body"` (grafana L132/L138, keycloak L101/L107 and rollback L129/L135, argocd L143/L149).
- `notify.sh`: SendGrid key `-H "Authorization: Bearer ${SENDGRID_API_KEY}"` (L39); PagerDuty routing key inside
  `_PD_PAYLOAD` passed as `-d "${_PD_PAYLOAD}"` (L59-65).

**Proven offline** the way the prior batch did: run each script under `sh` with stub `curl`/`jq`/`kubectl` on `PATH` that log
argv like `ps`; on current code the log holds each secret.

## Change — the idioms (all already in this repo), applied uniformly

- **A. Token/bearer headers → a 0600 header file.** `h="$(mktemp)"; ( umask 077; printf 'Name: %s\n' "$tok" > "$h" );
  curl … --header "@$h"`. Removed by the `cleanup` trap (Change T). argocd's Vault-token header file is the model; add the
  same for grafana's Vault token and keycloak's Vault token + bearer.
- **B. `jq` secret values → stdin with `jq -Rs`, not `--arg` and not `jq -Rn 'input'`.** `-Rn 'input'` is wrong: it breaks on
  an empty value (exit 5) and truncates a value with a newline at the first line; `-Rs` slurps the whole raw input into `.`
  and preserves both. Single secret: `printf '%s' "$secret" | jq -Rs --arg x "$nonsecret" '{…, field: .}'`. SA JWT login:
  `printf '%s' "$jwt" | jq -Rs --arg role "$role" '{role:$role, jwt:.}' | curl … --data @-`.
- **C. Two secrets in one body.**
  - Rollback bodies that already hold the fetched JSON (keycloak `$admin_secret`): transform it directly, no value on argv —
    `printf '%s' "$admin_secret" | jq -c '{data:{admin_password:.data.data.admin_password, db_password:.data.data.db_password}}' | curl … --data @-`.
  - Forward body (new admin + old db): `new` is hex (no newline), so
    `printf '%s\n%s' "$new" "$old_db" | jq -Rs 'index("\n") as $i | {data:{admin_password:.[0:$i], db_password:.[$i+1:]}}' | curl … --data @-`
    (split at the FIRST newline; the remainder is `old_db` verbatim, tolerating any content).
- **D. Bodies on stdin: `--data @-` for jq output, `--data-binary @-` where real newlines can occur.** jq output never has a
  trailing newline that matters, so `--data @-` is fine for the rotators. `notify.sh` messages can hold real line breaks, so
  build the SendGrid and PagerDuty payloads and pipe them with `--data-binary @-` (so the body is unchanged); the SendGrid
  key moves to a header file (A), the PagerDuty routing key goes into the piped payload, never `-d "$var"`.
- **E. `kubectl patch` secret → a 0600 temp patch file, NOT `/dev/stdin`.** `pf="$(mktemp)"; ( umask 077; printf '%s' "$bcrypt" | jq -Rs '{stringData:{"admin.password":., "admin.passwordMtime":$m}}' --arg m "$mtime" > "$pf" ); kubectl … patch … --patch-file "$pf"`.
  Removed by `cleanup`. (Resolves the rev-1 open question — no outside-tool unknown goes to the worker; our prove-before-dispatch rule.)
- **F. Slack webhook URL → off argv.** curl: `cfg="$(mktemp)"; ( umask 077; printf 'url = "%s"\n' "$slack_url" > "$cfg" ); curl … --config "$cfg"`
  (a Slack webhook URL holds no `"`/`\`, so the `--config` quoting trap does not apply; keep a comment saying so). grep:
  `pat="$(mktemp)"; ( umask 077; printf '%s\n' "$slack_url" > "$pat" ); grep -Fqf "$pat" "$slack_body"`. Both temp files removed by `cleanup`.

**Preserve exactly:** the rotation sequence, the rollback/restore logic, every URL and non-secret argument, output, and exit
behavior. Non-secret values (role names, usernames, the message text) may stay as arguments.

## Change T — the trap order, written per script (k3dm point 5)

A single `cleanup()` removes every temp file. Temp-file vars are initialised empty at the top; `cleanup` does `rm -f` on each.
`trap cleanup EXIT` is set **before the first `mktemp`** (so a failure between `mktemp` and the restore trap cannot leak a
file — a latent gap in argocd today). Then:
- Where a script sets `trap restore EXIT` / `trap rollback EXIT`, change it to `trap 'restore; cleanup' EXIT` (restore runs,
  then cleanup).
- Where a script does `trap - EXIT` on its success path before the Slack block, change it to `trap cleanup EXIT` (NOT clear),
  so the Slack block's header/pattern files are still removed.
- keycloak `rollback()` ends `trap - EXIT; exit 1`: change to `cleanup; trap - EXIT; exit 1` (or keep `cleanup` on EXIT and
  just `exit 1`). The spec's reviewer checks each of the three scripts has: cleanup set first, no path that clears EXIT
  without cleanup, and no temp file created before the trap.

## Change G — the existing guard (k3dm point 7)

Files: `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`,
`scripts/tests/bin/test_secret_argv.py`. Do:
- Remove the allowlist rows that name the four files for this bug (they currently suppress these very sites).
- Widen the rules to catch what they miss: a `-d "$(…secretvar…)"` login body; `-X POST "$slack_url"` and
  `grep -Fq -- "$slack_url"` (a URL var sourced from a k8s secret, no secret-word in the name — add a rule keyed on the
  `slack-incoming-webhook-url` source, or a named row that the fix then satisfies); `$old_bcrypt`/`$new_bcrypt` in `jq --arg`;
  `_PD_PAYLOAD` in `-d`. No false positive on the safe `--header "@file"`, `--data @-`/`--data-binary @-`, `--config`, `-Rs .`,
  `grep -Fqf` forms. After the fix the guard flags nothing in the four files with no allowlist rows for them.

## Tests

`scripts/tests/plugins/rotator_argv.bats` (+ the repo argv-stub helpers), run under busybox `sh` where possible:
- Per rotator: extract `args[0]`, run under stub `curl`/`jq`/`kubectl`/`base64`/`date` that log argv and return canned
  success; seed made-up secrets (Vault token, SA JWT, admin & db passwords, bcrypt hashes, the Slack webhook URL).
  - `assert_not_in_args` every secret across the whole log.
  - **Mode check:** each stub, when invoked, records the mode of any `@file`/`--config`/`--patch-file`/`-f` file it is given;
    assert it is `0600` at call time (catches a file made by a plain `>` under a loose umask). This replaces rev-1 N5.
  - Positive control: assert the final rotation step was reached (final PUT/patch/annotate seen), so behavior is proven kept.
  - Rollback path: force a mid-rotation failure; assert the restore ran AND no secret hit argv AND temp files were removed.
- `notify.sh`: stub `curl`; seed a made-up `SENDGRID_API_KEY` and `PAGERDUTY_ROUTING_KEY`; `assert_not_in_args` both; assert a
  message holding a real newline is sent unchanged (`--data-binary`), and the POSTs still happened.
- **Red on pre-fix:** every `assert_not_in_args` and the mode check fail on current code.

## Mutants (verifier)

- N1: restore any one `-H "X-Vault-Token: $t"`/`-H "Authorization: Bearer $t"` → that secret back in argv → its test red.
- N2: restore any one `jq --arg <secret>` → password/hash-in-argv test red.
- N3: restore `kubectl patch -p "$(…)"` → bcrypt-in-argv test red.
- N4: restore `notify.sh` `-d "${_PD_PAYLOAD}"` with the key inline → routing-key test red.
- N5: `-X POST "$slack_url"` / `grep -Fq -- "$slack_url"` back → Slack-URL-in-argv test red.
- N6: create a header/patch/config/pattern file with `>` under umask 022 instead of umask 077 → mode check red.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml` | Vault-token header file; jq secrets `-Rs` on stdin; bodies `--data @-`; Slack URL via `--config`/`grep -Fqf`; cleanup trap |
| `scripts/etc/argocd/platform-ops/keycloak-credential-rotator.yaml` | Vault + bearer header files; all jq-`--arg` secrets `-Rs` on stdin incl. token_body/rollback_body/verify_body/both reset-password/forward+rollback vault bodies; two-secret body per Change C; Slack URL; cleanup trap |
| `scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml` | login JWT on stdin; bcrypt via `--patch-file` temp (both patch sites); restore/set passwords on stdin; Slack URL; cleanup trap (set before first mktemp) |
| `scripts/etc/argocd/platform-ops/notify.sh` | SendGrid key header file; PagerDuty payload via `--data-binary @-`; cleanup trap |
| `scripts/tests/plugins/rotator_argv.bats` | the suite above |
| `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`, `scripts/tests/bin/test_secret_argv.py` | remove the four files' allowlist rows; widen rules per Change G; its own tests updated |

## Contract readers

- The three rotator manifests are delivered by ArgoCD (`scripts/etc/argocd/platform-ops/`); no code reads their script text —
  the change is internal to each pod's shell. `notify.sh` interface (env in, exit) unchanged.
- The guard (`secret_argv.py`/`check-secret-argv.py`) is read by the pre-commit / CI check; widening rules must not break other
  repos' lines — run the guard's own test suite.
- Temp files live only in the pod's ephemeral fs, 0600, removed by `cleanup`.

## What NOT to do

- Do not change the rotation sequence, rollback logic, timing, URLs, or any non-secret argument.
- Do not move a secret to an environment variable or a file wider than 0600; stdin or a 0600 temp file only.
- Do not touch the deprecated Jenkins `cert-rotator.sh`.
- Do not weaken `set -eu`, the traps, or the `--data @-`/`--data-binary @-` forms.

## Acceptance

```yaml
must:
  - each live rotator (grafana, keycloak, argocd) completes a rotation with every secret (Vault token, SA JWT, admin & db passwords, bcrypt hashes, Slack webhook URL) passed by stdin or a 0600 file, never as a process argument
  - notify.sh sends the SendGrid and PagerDuty calls with the key and the routing key off the command line, and a message with a real newline is sent unchanged
  - the rollback/restore path of each rotator still runs on failure, with its secrets also off argv
  - every header/patch/config/pattern temp file is 0600 at the moment the tool is called, and removed on every exit path (success, failure, rollback)
  - the widened guard flags no line in the four files once their allowlist rows are removed
must_not:
  - any stub (curl, jq, kubectl, grep) sees a Vault token, SA JWT, admin or db password, bcrypt hash, Slack webhook URL, SendGrid key or PagerDuty routing key in its argv
  - a rotation changes its result, order, or exit status versus current code
  - a secret is placed in an environment variable or a file wider than 0600
  - the deprecated Jenkins cert-rotator is modified
  - the guard blocks an existing safe line, or misses a secret-in-argv line in a rotator args block
evidence:
  - id: RA-E1
    kind: offline
    proves: all must and must_not except live rotation, via the argv-logging stubs, the mode check, the rollback test, and the guard
    intent: The rotator jobs and notify.sh no longer put tokens, passwords, hashes, keys or the Slack webhook URL on the command line, so they cannot be read from the pod's process list or a command log; rotation and rollback still run the same way.
  - id: RA-E2
    kind: live
    proves: the first must and the first must_not on the real cluster — a real rotation completes and the pod's process list / log show no secret
    intent: On the real cluster a credential rotation still works end to end and no secret shows while it runs. Run by the operator or Claude, never the worker. The three jobs run monthly on the 1st at 00:00; next is 2027-01-01, so the change either reaches the hub with one watched rotation before then or waits until after — it is NOT deployed on the 31st.
interface:
  - the three rotator manifests under scripts/etc/argocd/platform-ops/, notify.sh, scripts/tests/plugins/rotator_argv.bats, and the guard files
```

## Open question for the operator — none

Intent approved 2026-12-27; Jenkins excluded; the `kubectl --patch-file` unknown is resolved (0600 temp file), so nothing
outside-tool is left for the worker to guess.
