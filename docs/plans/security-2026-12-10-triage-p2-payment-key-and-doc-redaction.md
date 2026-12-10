# Security track — adversary-checks triage P2 fixes: generated payment-key fallback and redacted doc credentials

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); blind reviews (Fable, Neon) pending; intents pending
**Bugs:** `docs/bugs/2026-12-10-shopping-cart-seed-hardcoded-payment-encryption-key-fallback.md` (P2),
`docs/bugs/2026-12-10-committed-docs-contain-real-credential-values.md` (P2)
**Source:** `docs/security/2026-12-10-adversary-checks-k3d-manager-triage.md`
**Approval:** operator 2026-12-10: "can you have Fable/Neon review and send me the intents for approval", choosing "Triage P2 fixes"
**Intent approved:** pending
**Repo / branch:** `k3d-manager`; branch decided by the operator at dispatch (see Open question); base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low-medium (security track; one shell branch in a seed function, one test file, two doc edits; no live change)

## Goal

1. When the sandbox seed finds no `payment/encryption` in the target Vault and no canonical source, it writes a
   **freshly generated** 32-byte AES-256 key, never the literal published in this public repo.
2. Two committed docs stop showing real credential values; the text says `<REDACTED>` instead.

Neither change touches a live environment: every existing Vault keeps its key (the seed reuses an existing
`payment/encryption`), and nothing is rotated here. Whether live values must be rotated is a separate operator step
(see Out of scope).

## Facts (Claude, m4, 2026-12-10, read-only)

- `scripts/plugins/shopping_cart.sh:813-823` — the `payment/encryption` branch: reuse if present (`:813`), else copy
  from `_seed_source_data` (`:816-819`), else `:821`:
  `_vault_kv_put '{"key":"<40-char base64 literal>"}' payment/encryption`.
- The literal decodes to 28 bytes. Both consumers need 32: shopping-cart-payment Go
  `go/internal/crypto/encryption.go:26-41` (`decodeKey` = std base64 or hex; `len(key) != 32` → error "encryption key
  must be 32 bytes (AES-256)"); Java `EncryptionService.java:43-44` (`Base64.getDecoder().decode`, `SecretKeySpec(...,
  "AES")`, AES needs 16/24/32). So the fallback today is both public and unusable by the Go service.
- ESO reads it as property `key` of `secret/data/payment/encryption`
  (shopping-cart-infra `data-layer/secrets/payment-encryption-externalsecret.yaml:43-46`), rendered into
  `encryption-key`, mounted as `ENCRYPTION_KEY` (shopping-cart-payment `k8s/base/deployment.yaml:139-143`).
- Neighbouring branches already generate: `openssl rand -base64 24 | tr -d '=+/'` (`:749,764,779,794,809`). That
  stripping is fine for passwords but **must not** be copied here: stripping `+ / =` breaks standard base64 and can
  change the decoded length.
- `openssl rand -base64 32` prints 44 characters (standard alphabet, one `=` pad) that decode to exactly 32 bytes.
- Existing test `scripts/tests/plugins/shopping_cart_seed_idempotent.bats:284-298` asserts the source-copy path does
  not write the literal (`:296` greps for it). Its `openssl` stub (`:164-166`) prints `generated-secret` for any args;
  `curl` stub logs `"$*"` (including the `-d` payload) to `$CURL_LOG` (`:13-14`).
- Docs: `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` (a `curl -u 'jenkins-admin:<value>'` line) and
  `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:16-18` (three `password = <value>` lines). No test pins
  their content; `scripts/tests/fixtures/doc-dedup/pairs.jsonl` names the ESO doc path only.

## Change

### 1. `scripts/plugins/shopping_cart.sh` (`:820-822`, the `else` of the `payment/encryption` branch)

Old:
```
    else
      _vault_kv_put '{"key":"<the literal>"}' payment/encryption
    fi
```
New:
```
    else
      _enc_key=$(openssl rand -base64 32) || { _err "[acg-up] could not generate payment/encryption key"; return 1; }
      [[ "${_enc_key}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { _err "[acg-up] generated payment/encryption key has the wrong shape"; return 1; }
      _vault_kv_put "{\"key\":\"${_enc_key}\"}" payment/encryption
      unset _enc_key
    fi
```
Declare `_enc_key` with the function's other locals (find the `local` line of `shopping_cart_seed_sandbox_vault_kv`
and add it there; if the function declares none, add `local _enc_key=""` at the top of the function). No `tr`. No
`_info` line that prints the key. The key is not echoed or logged anywhere.

### 2. `scripts/tests/plugins/shopping_cart_seed_idempotent.bats`

- Make the `openssl` stub return a fixed valid 44-character base64 string when called as `openssl rand -base64 32`
  (for example `printf '%s\n' "$(printf 'A%.0s' {1..43})="`), and keep `generated-secret` for every other call so the
  existing tests are unchanged. Log each call's args to `$BATS_TEST_TMPDIR/openssl.log`.
- Replace the literal in `:296` with a check that needs no copy of it: the source-copy test asserts no POST to
  `payment/encryption` other than the one carrying `encryption-from-source`, and that `openssl rand -base64 32` was not
  called. (The literal must leave the test file too, so a grep of the repo for it finds only docs history.)
- New tests (names exact):
  1. `fallback generates a 32-byte payment/encryption key when absent and no source` — `TEST_PAYMENT_ENCRYPTION_EXISTS=0`,
     no `SEED_VAULT_SOURCE_ADDR`; asserts `openssl.log` has `rand -base64 32`; exactly one POST to `payment/encryption`
     whose payload is `{"data":{"key":"<the stub's 44-char value>"}}`; status 0.
  2. `fallback refuses a malformed generated key` — stub returns `abc` for `rand -base64 32`; asserts non-zero status,
     no POST to `payment/encryption`, stderr names "wrong shape", and the stub value is not in stderr.
  3. `fallback fails closed when openssl fails` — stub exits 1 for `rand -base64 32`; non-zero status, no POST to
     `payment/encryption`.
  4. `existing payment/encryption is never regenerated` — `TEST_PAYMENT_ENCRYPTION_EXISTS=1`; `openssl.log` has no
     `rand -base64 32`, no POST to `payment/encryption` (positive control for test 1).
  5. `plugin carries no literal payment key` — static: `grep -cE '\{"key":"[A-Za-z0-9+/=]{20,}"\}' shopping_cart.sh`
     is 0, and the plugin contains `openssl rand -base64 32`.

### 3. The two docs

Replace only the credential value with `<REDACTED>`, keeping the surrounding text so the doc still reads:
- `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` → `curl -sk -u 'jenkins-admin:<REDACTED>' …` (rest of
  the line unchanged).
- `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:16-18` → each `= <value>` becomes `= <REDACTED>`; the
  `← synced later/earlier/stale` annotations stay.
Add one line under each doc's title: `**Redacted:** 2026-12-10 — credential values removed (adversary-checks triage);
the old values remain in git history and are treated as exposed.`

## Files

| File | Change |
|---|---|
| `scripts/plugins/shopping_cart.sh` | `payment/encryption` fallback generates (Change 1) |
| `scripts/tests/plugins/shopping_cart_seed_idempotent.bats` | openssl stub, `:296` rewrite, tests 1-5 |
| `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md` | redact `:38`, add Redacted line |
| `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md` | redact `:16-18`, add Redacted line |

Existing tests that exercise the changed branch and must stay green unchanged except as listed:
`shopping_cart_seed_idempotent.bats` (all), `scripts/tests/plugins/vault_seed_hub.bats` (lists `payment/encryption`
as a key name only, `:58`), `scripts/tests/bin/machine_setup.bats:1848` (account name only).

## Contract readers

`secret/data/payment/encryption` property `key` (value shape changes only for newly seeded Vaults: 28-byte literal →
fresh 32-byte base64):
- writer: `scripts/plugins/shopping_cart.sh:813-823` (this change); hub copy path `_seed_source_data` (unchanged).
- reader: shopping-cart-infra and shopping-cart-infra-ldap `data-layer/secrets/payment-encryption-externalsecret.yaml:43-46`
  (unchanged; reads whatever string is there).
- reader: shopping-cart-payment `ENCRYPTION_KEY` (`k8s/base/deployment.yaml:139-143`) → Go `encryption.go:26-41`
  (now gets a valid 32-byte key), Java `EncryptionService.java:43-44` (valid AES-256 key).
- name-only references: `scripts/plugins/vault.sh:1212`, `scripts/etc/machine/secrets.hub.list:30`,
  `vault_seed_hub.bats:58`, `machine_setup.bats:1848` (key lists; unchanged).

## Rules

- bash 3.2 compatible (no `${var,,}`, no `mapfile`); `[[ =~ ]]` with an unquoted regex literal is fine on 3.2.
- shellcheck v0.9.0 clean; bats under bash 5 and `/bin/bash` 3.2; non-final `[[ ]]` in bats end with `|| false`.
- Never print or log the generated key; tests use a fixed stub value, never a real `openssl` call.
- LF only; minimal patch; no refactor of the neighbouring `postgres/*` or `redis/*` branches.

## What NOT to Do

- Do NOT copy the `tr -d '=+/'` pattern for this key.
- Do NOT change behaviour when `payment/encryption` exists or a canonical source exists.
- Do NOT edit docs other than the two listed (archive plans and the 2026-09-20 bug doc keep their history).
- Do NOT rewrite git history, rotate anything, or touch a live Vault.
- Do NOT update `memory-bank/`, create a PR, or skip hooks (`--no-verify`).

## Definition of Done

- [ ] Changes 1-3 as specified; tests 1-5 present by name; `:296` no longer holds the literal.
- [ ] `bats scripts/tests/plugins/shopping_cart_seed_idempotent.bats scripts/tests/plugins/vault_seed_hub.bats` green
      under bash 5 and `/bin/bash` 3.2; shellcheck clean.
- [ ] `git grep -c '<first 12 chars of the literal>' -- scripts` is 0.
- [ ] Commit `fix(security): generate payment/encryption fallback key; redact credentials in two docs`; report the SHA.

## Out of scope (operator steps, recorded in the bug docs)

- Whether any live Vault (hub, ACG sandbox) holds the published key or the published passwords: operator compares by
  hash on the host, never printing; if they match, rotate (payment data is demo / Stripe test mode).
- The Jenkins admin password: Jenkins is deprecated and not deployed; treat the value as exposed and never reuse it.
- An adversary-checks baseline of the triaged fingerprints (separate, adversary-checks repo).

## Open question (operator, at dispatch)

Branch: (a) `k3d-manager-v1.49.0` before the release PR — needs a fresh CI run and a re-promote; or (b) the next
branch after v1.49.0 merges (recommended: no live exposure today, and the seed only runs on a fresh Vault).

## Acceptance

```yaml
must:
  - id: M1
    text: a fresh seed with no payment/encryption and no canonical source writes a newly generated 32-byte base64 key to payment/encryption
  - id: M2
    text: the two docs show <REDACTED> where credential values were, with a Redacted note
must_not:
  - id: N1
    text: the plugin or its tests contain a literal payment key, or the fallback writes a fixed key
    red_on_prefix: tests 1 and 5 red on the base (literal at :821); mutant M-a (restore the literal) red
  - id: N2
    text: the seed writes a malformed or empty key, carries on after openssl fails, or prints the key
    red_on_prefix: tests 2 and 3 red on the base (no generation, so no shape check); mutants M-b (drop the regex check), M-c (drop the || return on openssl), M-d (add tr -d '=+/') red
  - id: N3
    text: an existing or source-provided payment/encryption is replaced
    red_on_prefix: invariant (base already reuses); test 4 and the rewritten source-copy test are positive controls; mutant M-e (generate before the exists check) red
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i bats on the two files under bash 5 and /bin/bash 3.2, shellcheck v0.9.0 image; pre-fix red in a scratch worktree; mutants M-a..M-e applied (count==1) and each red; diff of the two docs shows only value tokens replaced and the Redacted lines; adversary-checks secret-exposure rerun on the landed head shows no hit on shopping_cart.sh:821 or the redacted doc lines
    intent: "Tests on a laptop show that a brand-new environment now gets its own random payment encryption key instead of the one printed in this public repo, that setup stops rather than writing a bad key, that existing environments keep their key untouched, and that the two docs no longer show the passwords; a rerun of the secret scanner confirms those findings are gone."
interface:
  - shopping_cart_seed_sandbox_vault_kv: same signature; new failure messages "could not generate payment/encryption key" and "generated payment/encryption key has the wrong shape"
```

No live evidence: the fallback runs only when seeding a fresh Vault, and no environment is reseeded by this change.
The live question (does a running Vault hold a published value) belongs to the operator's hash comparison above.

## Review history

- rev 1 (Claude, 2026-12-10).
