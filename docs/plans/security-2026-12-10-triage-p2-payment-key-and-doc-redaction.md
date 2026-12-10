# Security track — adversary-checks triage P2 fixes: generated payment-key fallback and redacted doc credentials

**Status:** LANDED — 8c953fde (auto: land 2026-12-10; verify pending); rev 2, 2026-12-10 (Claude); Fable + Neon blind reviews folded in; intents approved; branch k3d-manager-v1.50.0 (operator, 2026-12-10)
**Bugs:** `docs/bugs/2026-12-10-shopping-cart-seed-hardcoded-payment-encryption-key-fallback.md` (P2),
`docs/bugs/2026-12-10-committed-docs-contain-real-credential-values.md` (P2)
**Source:** `docs/security/2026-12-10-adversary-checks-k3d-manager-triage.md`
**Approval:** operator 2026-12-10: "can you have Fable/Neon review and send me the intents for approval", choosing "Triage P2 fixes"
**Intent approval words:** "approve payment-key" (operator, 2026-12-10, replying to the E1 intent as sent)
**Intent approved:** operator, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0` (operator, 2026-12-10: "go for v1.50.0"); base = that branch's head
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
  `go/internal/crypto/encryption.go:25-52` (`NewEncryptionService` `:25-42`, `len(key) != 32` at `:37-39` → error
  "encryption key must be 32 bytes (AES-256)"; `decodeKey` `:44-52` = std base64 or hex); Java `EncryptionService.java:43-44` (`Base64.getDecoder().decode`, `SecretKeySpec(...,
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
- The function's locals are on `:727` (`local _src_hdr="" _src_json="" _stripe_sk=""`); a RETURN trap at `:738`
  removes the mode-600 `_src_hdr` file (it holds the source Vault token). The real `_err`
  (`scripts/lib/foundation/scripts/lib/system.sh:2193-2196`) exits, so the RETURN trap does not fire on an `_err` path:
  every existing `_err` in this function already leaves that file behind (known limitation, Out of scope).
- `_no_trace` (`system.sh:2317-2323`) turns xtrace off around one command and restores it; `:830` already uses it for
  the Stripe key. `scripts/k3d-manager:43-54` turns on `set -xv` (`DEBUG`) or a trace file (`ENABLE_TRACE`); without
  `_no_trace`, the key would appear in the trace (`_enc_key=`, the `[[ =~ ]]` line, the `_vault_kv_put` argument).
  The bats file does not define `_no_trace` today (`:7-11`); the `:830` call only works there because it sits inside
  `|| true`.
- Precedent writer: shopping-cart-infra (and `-ldap`) `vault/setup-database-secrets-engine.sh:212-213` already writes
  `secret/payment/encryption` from `openssl rand -base64 32`.
- Docs: `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` (a `curl -u 'jenkins-admin:<value>'` line; `:11`
  and `:17` already show `***`) and `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:17-19` (`:16` is the
  code fence; `:17` and `:18` are `password = <value>`, `:19` is `DB_PASSWORD = <value>`; `:18` and `:19` hold the same
  value). No test pins their content; `scripts/tests/fixtures/doc-dedup/pairs.jsonl:47` names the Jenkins doc path only.

## Change

### 1. `scripts/plugins/shopping_cart.sh`

New private helper, placed directly above `shopping_cart_seed_sandbox_vault_kv` (`:721`):
```
function _shopping_cart_seed_payment_key() {
  local _enc_key=""
  _enc_key=$(openssl rand -base64 32) || { _err "[acg-up] could not generate payment/encryption key"; return 1; }
  [[ "${_enc_key}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { _err "[acg-up] generated payment/encryption key has the wrong shape"; return 1; }
  _vault_kv_put "{\"key\":\"${_enc_key}\"}" payment/encryption
}
```
`local _enc_key=""` is declared on its own line before the assignment: `local _enc_key=$(…)` would mask the openssl
exit status. The `else` of the `payment/encryption` branch (`:820-822`) becomes:
```
    else
      _no_trace _shopping_cart_seed_payment_key
    fi
```
No `tr`. No line prints the key. The key never appears in xtrace (the helper runs with xtrace off) or in an error
message.

### 2. `scripts/tests/plugins/shopping_cart_seed_idempotent.bats`

- In `setup()`, define `_no_trace` exactly as in `system.sh:2317-2323` and export it with the other helpers.
- `openssl` stub: when called as `openssl rand -base64 32`, append the args to `$BATS_TEST_TMPDIR/openssl.log` and
  print a valid 44-character key that differs per call (a counter file under `$BATS_TEST_TMPDIR`: call 1 prints 43
  `A` then `=`, call 2 prints 43 `B` then `=`). `OPENSSL_KEY_MODE` changes it: `malformed` prints
  `MALFORMED-SENTINEL`; `fail` prints the call-1 valid key and then exits 1. Every other call still prints
  `generated-secret` (no existing test asserts that value; `rand -base64 32` is unique to the new branch, the others are
  `-base64 24` and `-base64 36`).
- `:296`: replace the grep for the literal with: no `openssl rand -base64 32` in `openssl.log`, and exactly one POST
  line ending `payment/encryption`, the one carrying `encryption-from-source`. (The literal leaves the test file.)
- Extend the existing `reuses existing payment/encryption without PUT` (`:254-262`): also assert `openssl.log` has no
  `rand -base64 32` (positive control for test 1).
- New tests (names exact). Payload checks use `grep -F` on the POST line that ends `payment/encryption` (the `curl`
  stub logs `-w $'\n%{http_code}'`, so one entry spans two lines):
  1. `fallback generates a 32-byte payment/encryption key when absent and no source` — `TEST_PAYMENT_ENCRYPTION_EXISTS=0`,
     no `SEED_VAULT_SOURCE_ADDR`; `openssl.log` has `rand -base64 32`; exactly one POST to `payment/encryption`
     containing `-d {"data":{"key":"<call-1 key>"}}`; status 0; `$output` does not contain the call-1 key.
  2. `fallback refuses a malformed generated key` — `OPENSSL_KEY_MODE=malformed`; non-zero status; no POST to
     `payment/encryption`; `$output` contains `wrong shape` and not `MALFORMED-SENTINEL`.
  3. `fallback fails closed when openssl fails` — `OPENSSL_KEY_MODE=fail` (valid key on stdout, exit 1); non-zero
     status; no POST to `payment/encryption`; `$output` contains `could not generate` and not `wrong shape`, and not
     the call-1 key.
  4. `two fallback runs write different keys` — run the seed twice with fresh `CURL_LOG`s; the two `payment/encryption`
     payloads differ (call-1 key, then call-2 key).
  5. `plugin carries no literal payment key` — static, on `shopping_cart.sh`: no match for
     `key[\\"]*:[\\"]*[A-Za-z0-9+/=]{20,}` (catches single- and double-quoted forms); the file contains
     `openssl rand -base64 32` and `_no_trace _shopping_cart_seed_payment_key`.
  6. `fallback key stays out of xtrace` — `set -x` before `run shopping_cart_seed_sandbox_vault_kv` (fallback case);
     `$output` does not contain the call-1 key; `set +x` after.

### 3. The two docs

Replace only the credential value with `<REDACTED>`, keeping the surrounding text:
- `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` → `curl -sk -u 'jenkins-admin:<REDACTED>' …` (rest of
  the line unchanged).
- `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:17-19` → each `= <value>` (two `password =`, one
  `DB_PASSWORD =`) becomes `= <REDACTED>`; the `← synced …` annotations stay.
Add one line **after each doc's header block** (after the last `**Field:**` line, not between the title and
`**Status:**`): `**Redacted:** 2026-12-10 — credential values removed (adversary-checks triage); the old values remain
in git history and are treated as exposed.`

## Files

| File | Change |
|---|---|
| `scripts/plugins/shopping_cart.sh` | new `_shopping_cart_seed_payment_key`; fallback calls it via `_no_trace` (Change 1) |
| `scripts/tests/plugins/shopping_cart_seed_idempotent.bats` | `_no_trace`, openssl stub, `:296` rewrite, `:254-262` extended, tests 1-6 |
| `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md` | redact `:38`, add Redacted line |
| `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md` | redact `:17-19`, add Redacted line |

Existing tests that exercise the changed branch and must stay green unchanged except as listed:
`shopping_cart_seed_idempotent.bats` (all), `scripts/tests/plugins/vault_seed_hub.bats` (lists `payment/encryption`
as a key name only, `:58`), `scripts/tests/bin/machine_setup.bats:1848` (account name only).

## Contract readers

`secret/data/payment/encryption` property `key` (value shape changes only for newly seeded Vaults: 28-byte literal →
fresh 32-byte base64):
- writer: `scripts/plugins/shopping_cart.sh:813-823` (this change); hub copy path `_seed_source_data` (unchanged).
- writer: shopping-cart-infra and `-ldap` `vault/setup-database-secrets-engine.sh:212-213` (unchanged; same
  `openssl rand -base64 32` shape this change adopts).
- checked, not a reader: `scripts/plugins/e2e.sh:831-836` generates its own hex key for `payment-encryption-key` and
  does not read Vault.
- reader: shopping-cart-infra and shopping-cart-infra-ldap `data-layer/secrets/payment-encryption-externalsecret.yaml:43-46`
  (unchanged; reads whatever string is there).
- reader: shopping-cart-payment `ENCRYPTION_KEY` (`k8s/base/deployment.yaml:139-143`) → Go `encryption.go:25-52`
  (now gets a valid 32-byte key), Java `EncryptionService.java:43-44` (valid AES-256 key).
- name-only references: `scripts/plugins/vault.sh:1212`, `scripts/etc/machine/secrets.hub.list:30`,
  `vault_seed_hub.bats:58`, `machine_setup.bats:1848` (key lists; unchanged).

## Rules

- bash 3.2 compatible (no `${var,,}`, no `mapfile`); `[[ =~ ]]` with an unquoted regex literal is fine on 3.2.
- shellcheck v0.9.0 clean; bats under bash 5 and `/bin/bash` 3.2; non-final `[[ ]]` in bats end with `|| false`.
- Never print or log the generated key, including under xtrace; tests use stub values, never a real `openssl` call;
  bats `run` merges stderr into `$output`, so leak checks assert on `$output`.
- LF only; minimal patch; no refactor of the neighbouring `postgres/*` or `redis/*` branches.

## What NOT to Do

- Do NOT copy the `tr -d '=+/'` pattern for this key.
- Do NOT change behaviour when `payment/encryption` exists or a canonical source exists.
- Do NOT edit docs other than the two listed (archive plans and the 2026-09-20 bug doc keep their history).
- Do NOT rewrite git history, rotate anything, or touch a live Vault.
- Do NOT update `memory-bank/`, create a PR, or skip hooks (`--no-verify`).

## Definition of Done

- [ ] Changes 1-3 as specified; tests 1-6 present by name; `:254-262` extended; `:296` no longer holds the literal.
- [ ] `bats scripts/tests/plugins/shopping_cart_seed_idempotent.bats scripts/tests/plugins/vault_seed_hub.bats` green
      under bash 5 and `/bin/bash` 3.2; shellcheck clean.
- [ ] `git grep -q '<first 12 chars of the literal>' -- scripts` finds no match (exit 1).
- [ ] Commit `fix(security): generate payment/encryption fallback key; redact credentials in two docs`; report the SHA.

## Out of scope (operator steps, recorded in the bug docs)

- Whether any live Vault (hub, ACG sandbox) holds the published key or the published passwords: operator compares by
  hash on the host, never printing; if they match, rotate (payment data is demo / Stripe test mode).
- The Jenkins admin password: Jenkins is deprecated and not deployed; treat the value as exposed and never reuse it.
- An adversary-checks baseline of the triaged fingerprints (separate, adversary-checks repo).
- The literal stays in three history docs on purpose: `docs/bugs/2026-09-20-seed-clobbers-real-payment-secrets.md`
  (2) and two files under `docs/plans/archive/2026-08-20-pre-v1.26/` (1 and 3). The E1 scanner rerun still hits
  those; only `scripts/` and the two redacted docs must be clean.
- Pre-existing, captured separately as a P3 bug: every seeded secret travels as `curl -d` on argv (`shopping_cart.sh:676-680`,
  visible to `ps` and to xtrace), and `_err` exits skip the RETURN trap that removes `_src_hdr` (`:738`).

## Open question (operator, at dispatch)

Branch: (a) `k3d-manager-v1.49.0` before the release PR — needs a fresh CI run and a re-promote; or (b) the next
branch after v1.49.0 merges (recommended: no live exposure today, and the seed only runs on a fresh Vault).

## Acceptance

```yaml
must:
  - id: M1
    text: a fresh seed with no payment/encryption and no canonical source writes a newly generated 32-byte base64 key to payment/encryption, different on each run
  - id: M2
    text: the two docs show <REDACTED> where credential values were, with a Redacted note
must_not:
  - id: N1
    text: the plugin or its tests contain a literal payment key, or the fallback writes a fixed key
    red_on_prefix: tests 1, 4 and 5 red on the base (literal at :821); mutant M-a (restore the literal) red on 1, 4, 5
  - id: N2
    text: the seed writes a malformed or empty key, carries on after openssl fails, or the key appears in output, error messages or xtrace
    red_on_prefix: tests 2, 3 and 6 red on the base (no generation); mutants M-b (drop the regex check) red on 2, M-c (drop the || guard on openssl) red on 3, M-d (add tr -d '=+/') red on 1, M-f (add _info printing ${_enc_key}) red on 1, M-g (call the helper without _no_trace) red on 6
  - id: N3
    text: an existing or source-provided payment/encryption is replaced
    red_on_prefix: invariant (the base already reuses); the extended :254-262 test and the rewritten source-copy test are positive controls; mutant M-e (generate before the exists check) red on both
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i bats on shopping_cart_seed_idempotent.bats and vault_seed_hub.bats under bash 5 and /bin/bash 3.2, shellcheck v0.9.0 image; pre-fix red in a scratch worktree; mutants M-a..M-g applied (count==1) and each red on its named test; diff of the two docs shows only value tokens replaced and the Redacted lines; adversary-checks secret-exposure rerun on the landed head shows no hit on shopping_cart.sh or the redacted doc lines (the three history docs are expected hits)
    intent: "Tests on a laptop show that a brand-new environment now gets its own random payment encryption key instead of the one printed in this public repo, a different one every time, that setup stops rather than writing a bad key, that the key never shows up on screen or in debug traces, that existing environments keep their key untouched, and that the two docs no longer show the passwords; a rerun of the secret scanner confirms those findings are gone."
interface:
  - shopping_cart_seed_sandbox_vault_kv: same signature; new failure messages "could not generate payment/encryption key" and "generated payment/encryption key has the wrong shape"
  - new private helper _shopping_cart_seed_payment_key (no arguments)
```

No live evidence: the fallback runs only when seeding a fresh Vault, and no environment is reseeded by this change.
The live question (does a running Vault hold a published value) belongs to the operator's hash comparison above.

## Review history

- rev 1 (Claude, 2026-12-10).
- rev 2 (Claude, 2026-12-10): Fable READY WITH FIXES, Neon READY WITH FIXES; both found M-c not red (test 3 now feeds a
  valid key with exit 1 and checks the message) and the ESO lines off by one (`:17-19`, `DB_PASSWORD`). Folded in:
  helper run under `_no_trace` so the key stays out of xtrace (test 6, mutant M-g); key-absent checks on `$output`
  (mutant M-f); per-call stub values and a two-run test (bug doc's ask); `encryption.go` and `pairs.jsonl` facts
  corrected; locals `:727` and the separate-declaration reason; infra writer and `e2e.sh` in Contract readers;
  history docs and the argv/temp-header limitations in Out of scope; existing `:254-262` test extended instead of a
  duplicate; looser static regex; `grep -F` payload match; Redacted-line placement; DoD `git grep -q`.
