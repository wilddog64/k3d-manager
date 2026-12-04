# password-bundle rejects every public key from age 1.4.0 (post-quantum hybrid keys by default)

**Status:** OPEN — triaged P1 (operator), fix spec rev 1 below; intents await approval
**Priority:** P1 (operator, 2026-12-04: "fix P1 in v1.48.0")
**Introduced by:** pre-existing (the key check predates age 1.4.0; it broke when Homebrew's age moved to v1.4.0)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04 (intent approval)
**Triage:** P1 → v1.48.0 (operator, 2026-12-04)
**Branch:** k3d-manager-v1.48.0
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked). `ls docs/bugs/*password-bundle*` found 5 docs; `docs/bugs/2026-11-21-password-bundle-keychain-and-input-errors-give-no-next-step.md` added the `Invalid KEY` message (read, different root cause: message wording, not the key format)
**Classified:** P1 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — enroll/add-laptop reject every age 1.4.0 key with no verified workaround; Claude proposed P2. Higher stands until the operator decides (P1 blocks the v1.48.0 release PR).

## What happened

During verification of `hub-grafana-root-url` (2026-12-04, m4-air.local), the worker reported that `make test` failed in
`scripts/tests/plugins/password_bundle.bats`. Claude reproduced it on the release branch without that change:
18 of 22 tests `not ok`, each with `Invalid KEY: pass the full age1... public key that password-bundle-enroll printed.`
The same suite is green in CI (k3d-manager-v1.48.0 `dd5b8c20`, all check-runs success).

Cause, read-only on m4:
- `age --version` → `v1.4.0` (`/opt/homebrew/bin/age`).
- A throwaway `age-keygen` key starts `age1p` and is **1959 characters**. The classic X25519 key is 62.
- The check at `scripts/plugins/password_bundle.sh:91` is `[[ "$key" =~ ^age1[02-9ac-hj-np-z]{58}$ ]]`, which only
  accepts the 58-character classic body. Every age 1.4.0 key fails it.

The test fixtures generate keys with the local `age-keygen`, so the suite fails on any host with age 1.4.0. The real
command fails the same way: a laptop enrolled with age 1.4.0 prints a key that `password-bundle-add-laptop` and
`-add-recipient` refuse. CI passes only because its `age` is older.

## Fix options (for triage)

- Accept post-quantum hybrid recipients as well. Prove the exact format first, from age v1.4.0's source at the tag
  (prefix, bech32 HRP, length) and from a live capture. Keep rejecting malformed keys.
- Or make enrollment generate a classic X25519 key, if age 1.4.0 has a flag for it (prove it from the source or
  `--help`). Decide whether post-quantum recipients are wanted at all; see the 2026-12-04 ideas row "post-quantum watch".
- Pin the CI and test `age` version explicitly, so a version change shows up as a deliberate bump.

## Fix spec (rev 1)

**Approval:** operator, 2026-12-04 — "fix P1 in v1.48.0"
**Intent approved:** (pending)
**Risk:** medium (key generation for an encrypted secrets bundle). Neon blind spec review before dispatch.
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.

### Decision: classic X25519 keys only, for now

age refuses to encrypt to a mix of post-quantum and classic recipients, and every recipient enrolled so far is
classic. Accepting post-quantum keys would break publishing as soon as one was added. So enrolment asks for a classic
key, and a post-quantum key gets a clear message. Moving the bundle to post-quantum keys (re-enrolling every laptop at
once) stays in the 2026-12-04 ideas row "post-quantum watch".

### Proof of the external behaviour

- **age v1.4.0 source** at tag `v1.4.0` (`27282b6f`), read 2026-12-04:
  - `cmd/age-keygen/keygen.go:70` is `flag.BoolVar(&pqFlag, "pq", true, ...)`. Usage, lines 21 and 25: `age-keygen
    [-pq=false]`, "Generate a classic X25519 key pair, instead of a post-quantum hybrid ML-KEM-768 + X25519 one".
  - `pq.go:44,50,92`: post-quantum recipients use the bech32 HRP `age1pq`, so they start with `age1pq1`. `keygen.go:44`
    gives the length as "age1pq1pd[... 1950 more characters ...]".
  - `age.go:125-135,212-214`: `Encrypt` fails with `incompatibleLabelsError` when recipients' labels differ, and
    post-quantum recipients carry the `postquantum` label. So the two kinds cannot be mixed in one file.
- **Live, m4-air.local, 2026-12-04, age v1.4.0:**
  - plain `age-keygen` gives a 1959-character `age1p…` key;
  - `age-keygen -pq=false` gives a 62-character key that matches `^age1[02-9ac-hj-np-z]{58}$`;
  - encrypt and decrypt with that key round-trips. age 1.4.0 also prints `age: warning: the encrypted file could be
    decrypted by a future quantum computer` on stderr when it encrypts to classic recipients.
- **Live, m5-air.local (hub), 2026-12-04:** age v1.3.2. `age-keygen -pq=false` works and gives a classic key.
- **CI:** `apt-get install -y age` gives age 1.1.1 (`docs/bugs/2026-11-18-ci-red-password-bundle-age-keygen-missing.md:24`).
  age 1.1.1 has no `-pq` flag. Go's `flag` package rejects an unknown flag with `flag provided but not defined: -pq`
  and exit status 2.

### Change

1. **`scripts/plugins/password_bundle.sh`, `password_bundle_enroll`** (lines 81-84):
   - Generate with `age-keygen -pq=false`. If that fails (age before 1.3 has no `-pq` flag), run `age-keygen` with no
     flags.
   - Derive the public key with `age-keygen -y` as now.
   - **Before** the Keychain write, check the key against the same classic pattern `add_recipient` uses. On a mismatch,
     print `age-keygen made a post-quantum key; install age 1.3 or newer, or report this.` to stderr, and return 1. Do
     not call `security`, and print nothing on stdout.
   - The identity must still never reach argv, a file or the terminal (the existing `security -i` stdin path stays).
2. **`scripts/plugins/password_bundle.sh`, `password_bundle_add_recipient`** (line 91): keep the classic pattern. When
   `KEY` starts with `age1pq1`, the message is `Invalid KEY: post-quantum (age1pq1...) keys are not supported yet; on
   that laptop run make password-bundle-enroll FORCE=1 and pass the new key.` Every other bad key keeps today's message.
   Both start with `Invalid KEY`.
3. **Line 135** (publish's recipient check): unchanged. It already refuses a non-classic line.
4. **`scripts/tests/plugins/password_bundle.bats`:**
   - **Fixtures** (lines 11-12): make `TEST_ID`/`TEST_ID2` with `age-keygen -pq=false`, falling back to `age-keygen`.
     Assert that `KEY1` and `KEY2` match the classic pattern, so the fixture checks its own target.
   - **New tests**, each with an `age-keygen` stub that replaces the pass-through one for that test only:
     - *age 1.4 shape:* with `-pq=false`, run the real `age-keygen` without the flag. With no flags, print a fake
       post-quantum identity (`AGE-SECRET-KEY-PQ-1` followed by bech32 characters). `-y` on that identity prints
       `age1pq1` plus 1950 bech32 characters. Assert that enrol succeeds, prints a classic key, stores an identity, and
       that the argv log shows `age-keygen <-pq=false>`.
     - *age 1.1 shape:* `-pq=false` prints `flag provided but not defined: -pq` and exits 2. With no flags, run the
       real tool. Assert that enrol succeeds with a classic key.
     - *both post-quantum:* `-pq=false` fails, and no flags gives the fake post-quantum identity. Assert that enrol
       fails, `security` is never called with `add-generic-password`, stdout has no `age1` key, and the Keychain
       identity is unchanged.
     - *add a post-quantum key:* `add two "age1pq1<1950 chars>"` fails, with `Invalid KEY` and `post-quantum` in the
       output, and the recipients file is unchanged. A classic `KEY2` is then accepted (positive control).
5. **`docs/howto/service-password-travel-bundle.md`:** one sentence. With age 1.4 and newer, enrol asks for a classic
   key, because the bundle cannot mix the two kinds. A key starting `age1pq1` means the laptop should re-run enrol.

### Contract readers

| Reader / writer | file:line | Change |
|---|---|---|
| enrol (writer of the key and the Keychain identity) | `scripts/plugins/password_bundle.sh:81-84` | changed (1) |
| add-recipient (reader of `KEY`) | `scripts/plugins/password_bundle.sh:91` | message only (2) |
| publish (reader of `recipients`) | `scripts/plugins/password_bundle.sh:135` | unchanged |
| `make password-bundle-enroll` / `-add-recipient` / `-add-laptop` | `Makefile:2552-2555` | unchanged (they call the functions) |
| test fixtures and stubs | `scripts/tests/plugins/password_bundle.bats:9-12,38-48` | changed (4) |
| CI tool check | `scripts/tests/lib/ci_setup_installs_test_tools.bats:29,33` | unchanged |
| how-to | `docs/howto/service-password-travel-bundle.md:3` | changed (5) |
| DR drill key (separate key, not the bundle) | `docs/howto/hub-dr-drill.md:38` | unchanged. A post-quantum DR key works with the hub's age 1.3.2 |

### Files

| File | Change |
|---|---|
| `scripts/plugins/password_bundle.sh` | enrol: `-pq=false` with fallback, check before the Keychain write; add: post-quantum message |
| `scripts/tests/plugins/password_bundle.bats` | classic fixtures with an assert; 4 new stubbed tests |
| `docs/howto/service-password-travel-bundle.md` | one sentence |

### What NOT to do

- Do not accept `age1pq1` recipients anywhere, and do not loosen the classic pattern.
- Do not parse `age --version`. Use the flag and the fallback, then the pattern check.
- Do not write the identity to a file, argv or the terminal. Do not change the Keychain service or account names.
- Do not change publish, show, the schedule or `.github/`.
- Do not commit.

### Worker gate

`bats scripts/tests/plugins/password_bundle.bats` under bash 5 and under `/bin/bash` 3.2 (clean `env -i` PATH with
`/usr/sbin:/sbin`), plus `shellcheck -S warning scripts/plugins/password_bundle.sh`. The sandbox has no Keychain and no
network; the suite stubs both. Claude reruns everything outside the sandbox with the real age 1.4.0, and CI covers
age 1.1.1.

## Acceptance

```yaml
must:
  - id: M1
    text: On a host with age 1.4.0, make password-bundle-enroll stores a classic X25519 identity and prints a classic age1 key that password-bundle-add-laptop accepts; the whole password_bundle.bats suite passes there and on age 1.1.1 (CI).
  - id: M2
    text: Enrolment still works with an age-keygen that has no -pq flag (falls back to plain age-keygen).
  - id: M3
    text: A post-quantum KEY passed to add-recipient or add-laptop is refused with an Invalid KEY message naming post-quantum and telling the operator to re-enrol; the recipients file is unchanged.
must_not:
  - id: N1
    text: Enrolment never stores a post-quantum identity in the Keychain or prints a post-quantum key.   # red on pre-fix with the age-1.4-shape stub (pre-fix stores and prints the PQ pair)
  - id: N2
    text: The bundle never gains a post-quantum recipient.   # red on the mutant that loosens line 91 to also accept age1pq1 keys
interface:
  - enrol output format unchanged (key on line 1, then the add-laptop hint); Keychain service/account unchanged
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2]
    command: Claude runs password_bundle.bats outside the sandbox on m4 (age 1.4.0) under bash 5 and bash 3.2 - all pass; the new tests are red on pre-fix password_bundle.sh; mutants each make a named test red - drop the -pq=false call, drop the fallback, drop the pattern check before the Keychain write, accept age1pq1 at line 91; then CI (age 1.1.1) green on every check-run of the pushed head
    intent: "Proves before release that a laptop with the current age can enrol and be added to the travel bundle, and that a post-quantum key can never get into the bundle and break publishing."
```
