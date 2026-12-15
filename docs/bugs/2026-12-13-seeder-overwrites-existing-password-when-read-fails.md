# The sandbox seeder replaces an existing Vault password when it cannot read it

**Status:** LANDED `3bf63e56` on `k3d-manager-v1.50.0` (2026-12-13) — 778 tests in 48 related files green, 9 of 9 deliberate breakages caught, checked against a real throwaway Vault; not live yet
**Priority:** P2 (loses data, but needs a failed read at the wrong moment, and Vault keeps old versions)
**Triage:** fix now → v1.50.0 — operator, 2026-12-13 ("go ahead to fix it in v1.50.0")
**Branch:** `k3d-manager-v1.50.0`
**Depends on:** `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` landed (same file); no sandbox start before this fix is in
**Introduced by:** pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-13
**Intent approval words:** "approved" (2026-12-13, to: "Do you approve these two checks, and stopping setup when the source Vault can't be reached?")
**Intent approved:** operator, 2026-12-13
**Policy:** an unreachable source Vault stops the run (operator, 2026-12-13, same answer)
**Prior art:** `docs/bugs/2026-09-20-seed-clobbers-real-payment-secrets.md` (found by slug) — read, different root cause: that fix added the existence check, which this bug defeats.
Similarity search: best 0.82 `docs/bugs/2026-07-07-acg-up-vault-kv-put-swallows-http-status.md`, same helper family, the write side

## What happens

`_vault_kv_exists` (`scripts/plugins/shopping_cart.sh`) returns "no" for every `curl` failure, not only for a missing key (HTTP 404). A timeout, a
sealed Vault, a refused login or a dropped tunnel all look like "this secret does not exist". The seeder then copies the value from the source Vault or
makes a new random password, writes it over the old one, and returns 0. The seeder writes to the hub's Vault by default, so services that still use the old
password stop logging in. The Stripe and PayPal keys take the same path: with no source value, a placeholder would replace the real key.

Reproduced 2026-12-13 on m4 with fake tools only, on the Vault login a1 worktree (the check is the same on the release branch): `redis/cart` held a password,
the read failed, the write worked. Result: return code 0, password overwritten. Not seen live.

## Vault's answers, proved

Throwaway `hashicorp/vault:1.18.3` in dev mode on m4, 2026-12-13, `GET /v1/secret/data/<key>` (the hub runs 1.20.1, same KV v2 API):

| Case | HTTP code |
|---|---|
| found | 200 |
| missing | 404 |
| deleted, history kept | 404 |
| secret engine not mounted | 404 (the write that follows fails too, so nothing is lost) |
| refused login | 403 |
| sealed | 503 |
| no connection | 000 |

## Change

1. `_vault_kv_exists_impl`: ask `curl` for the HTTP code (`-s -o /dev/null -w '%{http_code}'`, no `-f`). Return 0 for 200, 1 for 404, 2 for anything else. On 2 print
   the path and the code, never a token. The two early exits in the same function (no hub login, no temp header file) return 1 today, which now means
   "missing": both return 2. `curl` failing to connect prints `000` and exits non-zero; read the code, not the exit status. The same holds for change 4.
2. Every caller has the form `if _vault_kv_exists X; then ... else ...`. The first line of each `else` becomes `[[ $? -eq 1 ]] || return 1`, so an unknown
   answer stops the seeder before it reads, makes or writes anything. 14 places in `scripts/plugins/shopping_cart.sh`.
3. `bin/cluster-up:1279` (LDAP users): the same check, `exit 1` with a message.
4. `_shopping_cart_seed_source_data`: the same three answers. 200 prints the data, 404 prints nothing and returns 0, anything else returns 1 with the path and
   the code. Every `_src_json=$(_shopping_cart_seed_source_data ...)` ends in `|| return 1`. Otherwise an unreachable source Vault gives a new random password
   or a Stripe placeholder where a real value exists.

Found and missing behave exactly as today.

## Files

| File | Change |
|---|---|
| `scripts/plugins/shopping_cart.sh` | changes 1, 2 and 4 |
| `bin/cluster-up` | change 3 |
| `scripts/tests/plugins/shopping_cart_seed_idempotent.bats` | the `curl` stub answers with HTTP codes as above; tests 1 to 5 |
| `scripts/tests/plugins/vault_app_token_integration.bats` | its `curl` stub answers with HTTP codes |
| `scripts/tests/bin/cluster_up.bats` | test 6 |
| `CHANGELOG.md` | one line |

## Contract readers

`_vault_kv_exists` is used 14 times in `scripts/plugins/shopping_cart.sh` and once in `bin/cluster-up`; nothing else calls it. `_shopping_cart_seed_source_data` is
used only in `scripts/plugins/shopping_cart.sh`, and `_seed_source_data` is its old name there.

## Tests

1. `an unknown answer for an existing key stops the seeder and writes nothing` (codes 403, 503 and 000, one key in each group; also a failed `mktemp` for the header file)
2. `a missing key is still created and a found key is still reused`
3. `an unreachable source Vault stops the seeder instead of making a new password or a Stripe placeholder`
4. `a source Vault that does not have the key still falls back as before`
5. `every caller of the existence check handles the unknown answer` (counts the callers and the guards; control: a planted caller without a guard is found)
6. `the LDAP user step stops on an unknown answer and does not change a password`

## Acceptance

```yaml
must:
  - id: OW-M1
    text: "A found key is reused and a missing key is created, as before."
  - id: OW-M2
    text: "An unknown answer from the target or the source Vault stops the run with return code 1 and a message with the path and the HTTP code."
must_not:
  - id: OW-N1
    text: "A key is written after an unknown answer for it (red on pre-fix: the password is overwritten and the seeder returns 0)."
  - id: OW-N2
    text: "A placeholder or a random value is written because the source Vault could not be reached (red on pre-fix)."
evidence:
  - id: OW-E1
    proves: [OW-M1, OW-M2, OW-N1, OW-N2]
    kind: offline
    intent: "Shows that when setup cannot check whether a password exists, it stops and leaves everything as it was, and that normal setup still works."
    text: "Tests 1 to 6, red on pre-fix, one mutant per change."
  - id: OW-E2
    proves: [OW-M1]
    kind: live
    intent: "Shows on the next sandbox start that setup finishes, and that the passwords already stored in the hub's Vault are the same before and after."
    text: "The operator starts a sandbox; before and after, compare the version number of each key (metadata only, never a value)."
interface:
  - scripts/plugins/shopping_cart.sh
  - bin/cluster-up
```

## What NOT to Do

- No live cluster commands and no real values in tests.
- Do not retry in this fix; a stopped run can be started again.
- Do not change what is written for a missing key, or any message text that a test or a dashboard reads.
