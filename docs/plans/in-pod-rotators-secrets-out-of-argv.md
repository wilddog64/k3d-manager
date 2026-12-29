# In-pod credential-rotators and notify.sh keep secrets out of process arguments

**Status:** LANDED — cf4867ef (auto: land 2026-12-28; verify pending); , rev 5, 2026-12-27 (security agent, Opus 4.8; three phases of the trap by Claude; Neon twice: NOT READY for rev 2, READY WITH FIXES for rev 4, its eight points are worked in)
**Intent approval words:** "approved" (operator, 2026-12-27, to the intent card of the security agent)
**Priority:** P2, security track, no release.
**Fixes:** `docs/bugs/2026-12-21-in-pod-scripts-put-secrets-in-argv.md`
**Fixes note:** live rotators (grafana, keycloak, argocd) + `notify.sh`. Deprecated Jenkins `cert-rotator.sh` EXCLUDED — note in the bug.
**Intent approved:** operator, 2026-12-27
**Branch:** `k3d-manager-v1.52.0` (security track, no release slot)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** seccheck (Opus 4.8).
**Live verification:** operator or Claude only, never the worker. k3dm also runs the scripts in the real image
(`alpine/k8s:1.33.13`, busybox, uid 65534, 128 MB, no network) when checking.
**Risk:** medium — live credential-rotation jobs; rotation AND rollback must be preserved exactly.

## Defect

In-pod rotator scripts (embedded `args:` shell, `set -eu`) and `notify.sh` pass secrets as process arguments, visible in the
pod's process list and any command log. Secret kinds and corrected sites (code, 2026-12-27; keycloak numbers per Neon):

- SA JWT at each Vault login `-d "$(jq … --arg jwt "$jwt" …)"`: grafana L109, keycloak L75, argocd L112.
- Vault token / Keycloak bearer in `-H "X-Vault-Token: $…"` / `-H "Authorization: Bearer $…"`: grafana L111/L114/L120;
  keycloak L77/L96/L121 (Vault) and the bearer at user-lookup, forward reset-password L119, rollback reset-password/vault
  restore. (argocd already uses a header file for its Vault token — keep it.)
- Passwords/hashes in `jq --arg`: keycloak `token_body` L83, `rollback_body` L91, `verify_body` L122, both reset-password
  bodies, forward+rollback vault bodies (admin+db); grafana restore/set (`$old`/`$new`, L114/L120); argocd restore/set
  (`$old_password`/`$new`, L126/L132) and bcrypt in `kubectl … patch -p "$(jq … --arg p "$old_bcrypt"/"$new_bcrypt" …)"` L124/L136.
  (NB: keycloak verify L122-123 has no bearer header — only `jq --arg password "$new"`.)
- **Slack webhook URL (a credential)** in argv: grafana L132/L138, keycloak L101/L107 and rollback L129/L135, argocd L143/L149.
- `notify.sh`: SendGrid key `-H "Authorization: Bearer ${SENDGRID_API_KEY}"` L39; PagerDuty routing key inside `_PD_PAYLOAD`
  via `-d "${_PD_PAYLOAD}"` L59-65.

Proven offline (as the prior batch): run each script under `sh` with argv-logging stubs; the current code shows each secret.

## Change W — one private working directory (Neon's design; replaces per-file mktemp + the fragile trap logic)

At the very top of each rotator script, **before anything is changed**:

```sh
umask 077
work="$(mktemp -d)" || exit 1          # before the first change: if it fails, nothing has been rotated to roll back
trap 'rm -rf "$work"' EXIT             # phase 1: clean-up only
```

**The trap has three phases, in the places where the scripts set and clear it today:**

| Phase | From | Trap |
|---|---|---|
| 1 | top of the script; the old values are not known yet | `trap 'rm -rf "$work"' EXIT` |
| 2 | where `trap restore EXIT` / `trap rollback EXIT` stands today, after the old values are read and the files of the rollback are written | `trap 'restore; rm -rf "$work"' EXIT` (keycloak: `rollback`) |
| 3 | where `trap - EXIT` stands today, when the rotation is complete, before the Slack notice | `trap 'rm -rf "$work"' EXIT` |

`restore` in phase 1 would write empty old values. **`restore` in phase 3 would put the old password back after every good rotation.** In keycloak `rollback()` is defined before phase 2 begins. Keycloak clears the trap in two places today: after the good rotation (phase 3), and in `rollback()` before `exit 1`; there it is `rm -rf "$work"; trap - EXIT; exit 1`.

- Every temp file afterward is a plain `> "$work/<fixed-name>"` — **distinct names for forward vs rollback** (e.g.
  `vault_hdr`, `bearer_hdr`, `rb_bearer_hdr`, `patch_fwd`, `patch_rb`, `slack_cfg`, `slack_pat`, body files). No further
  `mktemp`, no `umask` in a subshell, one line of cleanup.
- **Files the rollback needs are written BEFORE the first change** (the Vault/bearer header for the restore, the old values as
  finished request bodies). So `restore()`/`rollback()` create **no** temp file — except keycloak's new-token bearer header,
  which is created with `|| rollback_failed=1` and never aborts the restore.
- `restore()` must return 0 (its curl failures are already captured in `rollback_failed`/`|| true`); the EXIT trap of phase 2 is
  `trap 'restore; rm -rf "$work"' EXIT` so cleanup always runs. In keycloak `rollback()`, `rm -rf "$work"` stands **before**
  `exit 1` (Neon blocker 2 — `exit 1` inside the trap never reaches a trailing `; cleanup`).
- Mode checks (tests): the directory is `700`, each file `600`.

This removes Neon blockers 1 and 2 and major 5's umask/leak concerns: no `mktemp`/write happens inside a trap under `set -e`;
distinct names mean no forward file is overwritten; one `rm -rf "$work"` frees everything on every path.

## Change A-F — the idioms (unchanged intent, now writing into `$work`)

- **A. Token/bearer headers → `$work` header file, `curl --header "@$work/<name>"`.** argocd's existing header file is the model.
- **B. `jq` secret values → stdin, with the RIGHT output flag (Neon major 6):** `jq -Rsr` for form-urlencoded bodies
  (`token_body`/`rollback_body`/`verify_body` — raw bytes), `jq -Rsc` for JSON bodies (compact, so `--data @-` sends identical
  bytes). Never bare `-Rs` (quotes a string / pretty-prints). Single secret: `printf '%s' "$secret" | jq -Rsc --arg x "$nonsecret" '{…,field:.}'`.
  SA JWT login: `printf '%s' "$jwt" | jq -Rsc --arg role "$role" '{role:$role,jwt:.}' | curl … --data @-`.
- **C. Two secrets in one body.** Rollback bodies: transform the already-fetched `$admin_secret` JSON directly
  (`printf '%s' "$admin_secret" | jq -c '{data:{admin_password:.data.data.admin_password,db_password:.data.data.db_password}}'`),
  no value on argv. Forward (new admin + old db): `printf '%s\n%s' "$new" "$old_db" | jq -Rsc 'index("\n") as $i | {data:{admin_password:.[0:$i],db_password:.[$i+1:]}}'`.
- **D. Bodies on stdin:** `--data @-` for compact-JSON jq output; `--data-binary @-` in `notify.sh` (message may hold real newlines).
- **E. `kubectl patch` secret → `$work` patch file, `--patch-file "$work/patch_fwd"` (and `patch_rb`).** Written before the
  relevant change; the rollback patch file written up front. No `/dev/stdin`.
- **F. Slack webhook URL → off argv, degrading gracefully (Neon major 5):** write the URL to `$work/slack_cfg`
  (`url = "<slack_url>"`, no `"`/`\` in a Slack webhook) and `$work/slack_pat`; `curl … --config "$work/slack_cfg"`,
  `grep -Fqf "$work/slack_pat"`. If a write fails, degrade to the existing `slack_status=000` / `[response redacted]` path —
  **no nested `if`** inside the Slack block (the test extractor stops at the first `fi`). The Slack block is best-effort and
  must never fail a completed rotation.

  `head -c 64 "$slack_body"` gets `2>/dev/null || true`. When `slack_pat` cannot be written, the reply is `[response redacted]`: closed, not open.
- **H. `notify.sh`:** the two keys come in as exported variables, so every program it starts has them in its environment. Copy them to variables that are not exported and `unset SENDGRID_API_KEY PAGERDUTY_ROUTING_KEY` before the first outside program. The interface for the callers stays.
- **Note to C:** `$new` is 48 hex digits, so the first line break is always ours. The test puts line breaks and quotes into `$old_db`, not into `$new`.

**Preserve exactly:** rotation sequence, rollback logic, URLs, non-secret arguments, output, exit behavior.

## Change G — the guard, keyed on the jq parameter name (Neon blocker 3)

Files: `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`,
`scripts/tests/bin/test_secret_argv.py`. Today `secret_argv.py:49` (`jq-arg`) matches `_SECRET_WORD` only in the **shell
variable** name, so `--arg password "$old"` is NOT found. Do:
- Widen `jq-arg` to match the **jq parameter name**: `--arg(?:json)?\s+["']?{_NAME}["']?\s+{_WORD}\$` (with `_NAME`, not `_SECRET_WORD`: the bare word finds nothing, tried by Neon; so `--arg password`,
  `--arg admin_password`, `--arg db_password` are caught regardless of the shell var). Allowlist the one benign match
  (`bin/k3dm-orbstack-upgrade:76,177` `--argjson externalsecrets`).
- Add a rule for the Slack URL (`-X POST "$slack_url"` / `grep -Fq -- "$slack_url"`, a var sourced from the
  `slack-incoming-webhook-url` secret, no secret-word in the name), and add patterns for `$old_bcrypt`/`$new_bcrypt` in `jq --arg` and for `_PD_PAYLOAD` in `-d`; today the guard finds neither.
- The Slack rule also finds `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl:200` and `:206`: two allowlist rows with this bug as the reason; that file is not changed here. `test_secret_argv.py`: the number of `FORMS` and the `safe` set (`bin/k3dm-orbstack-upgrade`, `jq-arg`) follow.
- Remove the four files' allowlist rows for this bug. After the fix the guard flags nothing in the four files.
**The authoritative site list is the spec's Defect section AND the widened guard together** (the guard alone was not
authoritative in rev 2 — Neon blocker 3).

## Tests (Neon findings 4, 7, 8)

`scripts/tests/plugins/rotator_argv.bats`, plus the two EXISTING suites that these changes break:
- `scripts/tests/plugins/keycloak_credential_rotator.bats` — `:22-29` grep for `--arg admin_password "$new"` etc. and `:44`
  for literal `trap rollback EXIT`; update to the stdin/`jq -Rsc` forms and `trap 'rollback; rm -rf "$work"' EXIT`.
- `scripts/tests/plugins/platform_ops_rotators.bats` — `:72` greps literal `trap - EXIT` before the Slack notice on all three;
  update to the phase 3 form `trap 'rm -rf "$work"' EXIT`; the test must fail when `restore` or `rollback` is in that line. Phase 1 has the same text, so the `awk` check sets `disarmed=0` when it sees the trap of phase 2 and 1 only for a clean-up trap **after** it; phase 2 must have been seen.
  `:51-63` (test 4) runs only the Slack part of each script: give it `work` as a new temporary folder.
- New suite: extract each `args[0]`, run under stub `curl`/`jq`/`kubectl`/`grep`/`cat`/`base64`/`date` that log argv and the
  **mode of any `@file`/`--config`/`--patch-file`/`-f` path at call time** (portable: `python3 -c 'import os,sys;print(oct(os.stat(sys.argv[1]).st_mode & 0o777))'`), returning canned results. Stub `cat` for the SA-token path (`/var/run/secrets/...`, absent in CI) or point it at a scratch file. Fall back to `/bin/sh` if `busybox` is absent.
  - `assert_not_in_args` every secret (Vault token, SA JWT, admin/db passwords, bcrypt hashes, Slack URL, SendGrid key, PD key).
  - Decoded-bytes assertions: with empty, newline, and quote passwords, the stdin/patch bytes equal the pre-fix `jq -nr`/`jq -nc` output; assert call order and exit codes; assert no secret in stub `env`.
  - Reach the uncovered paths: stub a **non-2xx** Slack response so `grep -Fqf` runs; force keycloak `rollback_failed=1` so the rollback Slack block runs; force a mid-rotation failure so `restore`/`rollback` run — in each, `assert_not_in_args` and assert `$work` is removed.
  - **Phases:** after a complete rotation the last value written to Vault, Keycloak and the Argo CD secret is the new one, also when the Slack notice fails or the script ends with an error after phase 3 began; a failure before phase 2 (login refused, old value empty) writes nothing at all; a failure in phase 2 writes the old value back. The fake Vault keeps its state, so that the test compares the end state and not only the calls.
  - **Slack part with a folder that cannot be written** (`chmod 500`): exit 0, `WARN slack notice not delivered: HTTP 000`, no Slack address in the output, the new password stays in Vault.
  - Mode: assert `$work` is `700` and each file `600` at the moment the tool is called.
- **Red on pre-fix:** every `assert_not_in_args`, the decoded-bytes checks, and the mode check fail on current code.

## Mutants (verifier)

- N1: restore any `-H "…: $token"` → secret back in argv → test red.
- N2: restore any `jq --arg <secret>` → test red.
- N3: restore `kubectl patch -p "$(…)"` → test red.
- N4: restore `notify.sh` inline `-d "${_PD_PAYLOAD}"` → test red.
- N5: `-X POST "$slack_url"` / `grep -Fq -- "$slack_url"` back → Slack-URL test red (now reached via the non-2xx stub).
- N6: create `$work` or a file with a loose `umask 022` / drop `umask 077` → mode check red (run the suite under `umask 022`; no `mktemp` masks it now).
- N8: leave `restore`/`rollback` in the trap of phase 3, or set it already in phase 1 → the phases test red.
- N7: use bare `jq -Rs` instead of `-Rsr`/`-Rsc` → decoded-bytes check red.

## Files

| File | Change |
|---|---|
| `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml` | `$work` dir + trap; Vault-token header file; jq secrets on stdin (`-Rsc`); bodies `--data @-`; Slack URL `--config`/`-Fqf`; restore writes no file |
| `scripts/etc/argocd/platform-ops/keycloak-credential-rotator.yaml` | `$work` dir + trap; Vault + bearer header files (incl. a rollback bearer, `\|\| rollback_failed=1`); all jq secrets on stdin (`-Rsr` form bodies, `-Rsc` JSON) at token_body/rollback_body/verify_body/both reset-password/forward+rollback vault bodies; two-secret body per Change C; Slack URL; `rm -rf "$work"` before `exit 1` in rollback() |
| `scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml` | `$work` dir + trap; login JWT on stdin; bcrypt via `$work` patch file (both sites); restore/set passwords on stdin; Slack URL; keep its existing header-file idiom |
| `scripts/etc/argocd/platform-ops/notify.sh` | `$work` dir + trap; SendGrid key header file; PagerDuty payload via `--data-binary @-` |
| `scripts/tests/plugins/rotator_argv.bats` | the new suite above |
| `scripts/tests/plugins/keycloak_credential_rotator.bats` | update the argv/trap assertions to the new forms; five or more `--data @-` stay |
| `scripts/tests/plugins/platform_ops_rotators.bats` | update the `trap - EXIT` assertion to the phase 3 form, without `restore` or `rollback` |
| `scripts/lib/secret_argv.py`, `scripts/check-secret-argv.py`, `scripts/etc/agent/secret-argv-allowlist`, `scripts/tests/bin/test_secret_argv.py` | widen `jq-arg` to the jq param name + Slack-URL rule; allowlist `--argjson externalsecrets`; remove the four files' rows; its own tests |

## Contract readers

- The three rotator manifests are delivered by ArgoCD; no code reads their script text. `notify.sh` interface (env in, exit) unchanged.
- The guard is read by the pre-commit/CI check; the widened `jq-arg` must not flag other repos' safe lines — run `test_secret_argv.py` and a full-repo scan (only `--argjson externalsecrets` and the two lines of `ldap-password-rotator.yaml.tmpl` need the allowlist).
- `$work` lives only in the pod's ephemeral fs, `700`, with `600` files, removed by the EXIT trap.

## What NOT to do

- Do not change the rotation sequence, rollback logic, timing, URLs, or any non-secret argument.
- Do not create a temp file inside `restore()`/`rollback()` (except keycloak's new-token header, guarded), and do not put a
  secret in an environment variable or a file wider than `600`.
- Do not touch the deprecated Jenkins `cert-rotator.sh`.
- Do not let the Slack block fail a completed rotation; no nested `if` in it.

## Acceptance

```yaml
must:
  - each live rotator completes a rotation with every secret (Vault token, SA JWT, admin & db passwords, bcrypt hashes, Slack webhook URL) passed by stdin or a 0600 file under a 0700 $work dir, never as a process argument
  - notify.sh sends the SendGrid and PagerDuty calls with the key and routing key off the command line; a message with a real newline is sent unchanged
  - the rollback/restore path runs on failure with its secrets off argv and creates no temp file (except keycloak's guarded new-token header); $work is removed on every exit path including rollback's exit 1
  - request bytes (stdin and patch files) are identical to the pre-fix jq output for empty, newline and quote values
  - the widened guard flags no line in the four files once their rows are removed, and flags a reintroduced secret-in-argv
must_not:
  - restore or rollback runs after a completed rotation, or before the old values are read
  - any stub (curl, jq, kubectl, grep) sees a Vault token, SA JWT, password, bcrypt hash, Slack URL, SendGrid key or PagerDuty routing key in its argv or env
  - a rotation changes its result, order, or exit status versus current code (one wanted exception, agreed 2026-12-28: when bcrypt gives an empty hash, the argocd rotator now stops with exit 1 before it changes anything; before, it wrote the empty hash and ended with exit 0, which breaks the admin login and nobody sees it)
  - a secret lands in an environment variable or a file wider than 0600, or $work wider than 0700
  - the Slack block fails a completed rotation when a temp file cannot be written
  - the deprecated Jenkins cert-rotator is modified
evidence:
  - id: RA-E1
    kind: offline
    proves: all must and must_not except live rotation, via argv+env+mode logging stubs, decoded-byte checks, the non-2xx/rollback coverage, and the guard
    intent: The rotator jobs and notify.sh no longer put tokens, passwords, hashes, keys or the Slack webhook URL on the command line; rotation and rollback still run the same way and send the same bytes.
  - id: RA-E2
    kind: live
    proves: the first must and first must_not on the real cluster — a real rotation completes and the pod's process list/log show no secret
    intent: On the real cluster a credential rotation still works end to end and no secret shows while it runs. Operator or Claude, never the worker. The jobs run monthly on the 1st at 00:00; next is 2027-01-01, so the change reaches the hub with one watched rotation before then or waits until after — never deployed on the 31st.
interface:
  - the three rotator manifests under scripts/etc/argocd/platform-ops/, notify.sh, the three bats suites, and the guard files
```

## Open question for the operator — none

Intent approved; Jenkins excluded; all outside-tool unknowns resolved (busybox supports `mktemp -d`, `grep -Fqf`,
`( umask 077; … )`, `trap` per Neon's image notes; portable mode check specified).

## Known and left out

`notify.sh` now needs `jq`, so it checks for `curl` and `jq` first and ends with exit 0 when one is missing. This is part of the fix (agreed with the verifier, 2026-12-28); test 9 covers it.

`scripts/etc/ldap/ldap-password-rotator.yaml.tmpl` has the Slack address in arguments too (found by Neon). Its two rows stay in the allowlist under the same bug until a spec of its own.
