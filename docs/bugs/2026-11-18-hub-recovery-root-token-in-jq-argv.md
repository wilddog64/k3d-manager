# The hub's Vault root token and unseal keys are passed as process arguments

**Status:** LANDED `bda9c334` on `k3d-manager-v1.50.0` (2026-12-13) — 1,070 tests in 52 files green, 8 of 8 new tests red on the old code, 12 of 12 deliberate breakages caught, unsealing checked on a real throwaway Vault; the recovery drill is owed
**Priority:** P2
**Triage:** fix now → v1.50.0, security track, no release slot — operator, 2026-12-13 ("yes"); was v1.47.1, not fixed there
**Branch:** `k3d-manager-v1.50.0`
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Classified:** P3 by gemini-4-argon-medium, 2026-11-22; raised to P2 on 2026-12-13 (a security finding is never parked below P2)
**Waiting on:** live check — since 2026-12-13
**Intent approval words:** "approve both" (2026-12-13, to: "Do you approve the two checks for the root token fix from my last message?")
**Intent approved:** operator, 2026-12-13
**Depends on:** `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` landed (it changes `scripts/plugins/vault.sh` too)
**Prior art:** `docs/bugs/2026-10-01-cloudflared-credentials-exposed-in-process-argv.md` (0.76) — read, same class, other call sites
**Filed:** 2026-11-18; scope widened 2026-12-13

## Symptom

While these commands run, any program on the same Mac can read the values with `ps`. `_no_trace` hides them from traces, not from the process list.
Read in the code, not seen live:

| Place | What is exposed | When |
|---|---|---|
| `scripts/plugins/hub_recovery.sh:75` | root token, `jq --arg` | hub recovery, only when the Secret is missing and the Keychain is used |
| `scripts/plugins/vault.sh:1764-1765` | root token, `kubectl create secret --from-literal` | first-time Vault setup |
| `scripts/plugins/vault.sh:1767-1776` | every unseal key, `kubectl create secret --from-literal` | first-time Vault setup |
| `scripts/plugins/vault.sh:1789-1790` | unseal key, `kubectl exec ... vault operator unseal <key>` | first-time Vault setup |
| `scripts/plugins/vault.sh:633` | unseal key, same form | each unseal from the cached keys |

A `kubectl exec` argument is also part of the request URL, so an audit log would record the key.

Not part of this bug: the app secrets (`2026-12-13-vault-seed-puts-secret-values-in-argv.md`) and the Keycloak logins
(`2026-12-13-keycloak-admin-login-in-curl-argv.md`).

## Change

Use the two forms that `scripts/plugins/hub_data.sh` already uses:

1. **Secrets:** build the JSON with `jq` from stdin (`hub_data.sh:907-919` for the unseal keys, `:922` for the root token) and pipe it to `kubectl ... -f -`.
   Same Secret names, namespace, type `Opaque`, keys (`root_token`; `key-shares`, `key-threshold`, `shard-N`) and values. Keep the delete before each create.
   The namespace in the JSON comes from `$ns`, not a fixed name.
2. **Unseal:** pipe the key and run `sh -lc 'read -r SHARD; printf "%s" "$SHARD" | vault write -format=json sys/unseal key=-'` through
   `_vault_exec_stream --stdin` (`hub_data.sh:608`). This form is proven live by the recovery drill.
3. **Tracing:** the `printf` that feeds a pipe is itself traced. Each function that now holds such a `printf` runs its body with tracing off and restores the
   caller's setting, as `_hub_data_repoint_vault` does (`hub_data.sh:881`).
4. **Failures:** a failed `jq` or `kubectl` in the new pipelines stops the function with a message that names the Secret and no value. At `vault.sh:633` the
   warning still prints Vault's error but drops any line that contains the key (`hub_data.sh:611`). The checks for `invalid key` and
   `failed to decrypt keys from storage` keep working.

## Files

| File | Change |
|---|---|
| `scripts/plugins/hub_recovery.sh` | root token through stdin |
| `scripts/plugins/vault.sh` | two Secrets and two unseal calls through stdin |
| `scripts/tests/plugins/vault_secrets_no_argv.bats` (new) | tests 1 to 8 |
| `scripts/tests/plugins/vault.bats` | stubs at `:136`, `:152`, `:728`, `:733` follow the new form |
| `scripts/tests/plugins/vault_dr_shards.bats` | the stubs of one test: `_no_trace` dropped every command and `_kubectl` failed every write, which the old code ignored (added by operator approval, 2026-12-13: "approved") |
| `CHANGELOG.md` | one line |

## Contract readers

Readers of the Secrets `vault-root` and `vault-unseal` are unchanged, because names, keys and values stay the same: `_vault_login` and the cached unseal in
`vault.sh`, `hub_data.sh`, `scripts/etc/vault/unseal-watchdog.yaml.tmpl`, `scripts/lib/webhook/vault_status.py`, `bin/k3dm-orbstack-upgrade`, `bin/dr-drill`.
Writers: `vault.sh:1764-1776`, `hub_recovery.sh:75`, `hub_data.sh:907-922` (already right).

## Tests

Stub `kubectl`, `jq` and `security` as programs on `PATH` that record argv and stdin separately; `jq` then runs the real one. Build the fake token and keys
from pieces. Run under bash 5; `vault.sh` uses `declare -Ag` and cannot load in bash 3.2.
The `kubectl` stub runs the command after `--` with a fake `vault` first on `PATH` that checks its arguments by position and fails on any other form. A stub that
only searches for text once hid `vault vault policy write` (2026-12-13).

1. `first-time setup passes no root token or unseal key to any program as an argument`
2. `the vault-root and vault-unseal Secrets keep their names, keys and values` (three keys, one with `+`, `/` and `=`)
3. `hub recovery from the Keychain passes no root token as an argument and writes the same Secret`
4. `unsealing from cached keys passes no key as an argument and reads sealed=false`
5. `a key Vault rejects is still recognised as a stale cached key and is not printed`
6. `no token or key appears in the trace when the caller runs with set -x, and tracing is on again afterwards`
7. `a failed Secret write stops first-time setup with a message that names the Secret and no value`
8. `no plugin passes a root token or unseal key as an argument (control: a planted line is found)`

## Acceptance

```yaml
must:
  - id: RT-M1
    text: "All five places write the same Secrets and unseal Vault as before, with the token and keys on stdin only."
  - id: RT-M2
    text: "A failed write or a rejected key is still reported, without the value."
must_not:
  - id: RT-N1
    text: "A recorded argv of kubectl, jq or security contains the root token or an unseal key (red on pre-fix at all five places)."
  - id: RT-N2
    text: "The token or a key appears in output or in a trace (positive control: the same recorder finds a planted value)."
evidence:
  - id: RT-E1
    proves: [RT-M1, RT-M2, RT-N1, RT-N2]
    kind: offline
    intent: "Shows that setting up, recovering and unsealing Vault no longer puts the root token or an unseal key where other programs on the Mac can read it, and that everything else works as before."
    text: "Tests 1 to 8 under bash 5, red on pre-fix, one mutant per place, and one unseal against a throwaway Vault by Claude."
  - id: RT-E2
    proves: [RT-M1, RT-N1]
    kind: live
    intent: "Shows on the next recovery drill (a throwaway cluster, not the hub) that a real Vault can still be set up and unsealed, while a watcher that looks at the process list finds no key."
    text: "make dr-drill passes; a ps loop checks for the drill's own key and prints only found or not found."
interface:
  - scripts/plugins/vault.sh
  - scripts/plugins/hub_recovery.sh
```

## Rules for the worker

Write all 8 named tests in this round; a round without them is not finished. Run only `vault_secrets_no_argv.bats`, `vault.bats`, every other bats file that sources
`vault.sh` or `hub_recovery.sh`, `bats_negation_lint.bats`, and `shellcheck -S warning` on the two plugins. Do not run `make test` or `make test-pytest`; Claude runs the wide set.
No bats line starts with `! `. Before finishing, restore the pre-fix `vault.sh` and `hub_recovery.sh` once and report which tests go red.

## What NOT to Do

- No live cluster commands, no Keychain reads, no real token in a test.
- Do not change Secret names, keys or the order of the steps.
- Do not touch `hub_data.sh`, the unseal watchdog or the seeders.

## Who wrote what

Luna wrote the production change in two rounds. Both rounds came without tests that run it (round 2: eight names with bodies that never call the functions), so Claude wrote
`vault_secrets_no_argv.bats` as the independent check.
