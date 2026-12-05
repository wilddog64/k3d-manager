# password-bundle rejects every public key from age 1.4.0 (post-quantum hybrid keys by default)

**Status:** VERIFIED — offline evidence E1 is the whole Acceptance (operator, 2026-12-04: "yes" — no laptop re-enrolment; m4 age 1.4.0 and m2 age 1.3.2 are both already enrolled, presence-checked 2026-12-04); was: LANDED — k3d-manager@54014907 (Claude verify on m4 age 1.4.0: bats 28/28 bash 5 and bash 3.2, shellcheck clean, 7 tests red on pre-fix, 8/8 mutants red); **CI red on age 1.1.1** (`bd46c466`, run 47365493554: tests 8, 9, 12 — stubs call `-pq=false` without the spec's fallback). Claude's offline_tested mark was recorded before CI finished, which E1 requires; fix in child A `docs/plans/v1.48.0-pb-age-pq-child-a-stubs-age-1-1.md` **Update 2026-12-04:** child A `0e256c33` fixed the stubs; CI green on every check-run of `0e256c33` (age 1.1.1); on the hub since deploy/hub `0e256c33`.
**Fix commit:** 54014907
**Priority:** P1 (operator, 2026-12-04: "fix P1 in v1.48.0")
**Introduced by:** pre-existing (the key check predates age 1.4.0; it broke when Homebrew's age moved to v1.4.0)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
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

## Fix spec (rev 3)

**Approval:** operator, 2026-12-04 — "fix P1 in v1.48.0"
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "approved" (rev 3 intents as sent 2026-12-04; third Neon round skipped as proposed)
**Risk:** medium (key generation for an encrypted secrets bundle). Neon blind spec review `pb-age-pq-spec-neon` on
rev 1: NEEDS FIXES, with 4 blockers, 4 shoulds and 2 nits, all taken. Round 2 `pb-age-pq-spec-neon-r2` on rev 2:
NEEDS FIXES (1 blocker, 2 shoulds, 3 nits, all in the tests; it confirmed the design, the rc-2 fallback and the
contract readers), all taken below. Neon agreed that "classic keys only" is
safe, and that checking before the Keychain write is the right order.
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
  - `pq.go:44,50,92`: post-quantum recipients use the bech32 HRP `age1pq`, so they start with `age1pq1`. Total length
    1959 = `age1pq1` + 1952 characters (`keygen.go:44`'s "age1pq1pd[... 1950 more ...]" already counts `pd`).
    Post-quantum identities start `AGE-SECRET-KEY-PQ-1` (`pq.go:179`).
  - `age.go:125-135,212-214`: `Encrypt` fails with `incompatibleLabelsError` when recipients' labels differ, and
    post-quantum recipients carry the `postquantum` label.
- **Live, m4-air.local, 2026-12-04, age v1.4.0:**
  - plain `age-keygen` gives a 1959-character `age1pq1…` key;
  - `age-keygen -pq=false` gives a 62-character key matching `^age1[02-9ac-hj-np-z]{58}$`, printing `Public key:` on
    stderr;
  - encrypt and decrypt round-trip with that key. **Both** `age -e` and `age -d` print `age: warning: the encrypted
    file could be decrypted by a future quantum computer…` on stderr;
  - `age-keygen -nonexistent` exits **2** (Go's `flag` package on an unknown flag).
- **Live, m5-air.local (hub), 2026-12-04:** age v1.3.2. `age-keygen -pq=false` works and gives a classic key.
- **CI:** `apt-get install -y age` gives age 1.1.1 (`docs/bugs/2026-11-18-ci-red-password-bundle-age-keygen-missing.md:24`),
  which has no `-pq` flag, so `-pq=false` exits 2 with `flag provided but not defined: -pq` on stderr.

### Change

1. **`scripts/plugins/password_bundle.sh`, `password_bundle_enroll`** (`:81-84`):
   - Use a fresh `local kg_rc=0`; do not reuse the Keychain `rc`, which is 44 on a first enrol.
   - `identity="$(_run_command --no-exit --quiet -- age-keygen -pq=false 2>/dev/null)" || kg_rc=$?`.
   - Only when `kg_rc` is **2** (unknown flag, age before 1.3), run `_run_command --no-exit -- age-keygen 2>/dev/null`.
     Any other non-zero `kg_rc` returns 1 (a missing binary or a runtime error must not be hidden by a second try).
   - Derive the public key with `age-keygen -y` as now.
   - **Before** the Keychain write, check the key against the classic pattern `add_recipient` uses. On a mismatch,
     return 1 with nothing on stdout, nothing written to the Keychain, and one stderr line: for an `age1pq1` key,
     `age-keygen made a post-quantum key even with -pq=false; check your age version or report this.`, otherwise
     `age-keygen did not produce a classic age1 public key.`
   - Never use `2>&1` on `age-keygen`. The identity must never reach stdout, stderr, argv or a file; the existing
     `security -i` stdin path stays.
2. **`scripts/plugins/password_bundle.sh`, `password_bundle_add_recipient`** (`:91`): keep the classic pattern. When
   `KEY` starts with `age1pq1`, the message is `Invalid KEY: post-quantum (age1pq1...) keys are not supported yet; on
   that laptop run make password-bundle-enroll FORCE=1 and pass the new key.` Every other bad key keeps today's message.
   `password_bundle_add_laptop` (`:105-109`) gets this through `add_recipient`.
3. **Line 135** (publish's recipient check): unchanged. It already refuses a non-classic line.
4. **`scripts/tests/plugins/password_bundle.bats`:**
   - **Fixtures** (`:11-12`): generate before extracting the last line, so a failed `-pq=false` falls back even
     without `pipefail`: `id_raw="$(age-keygen -pq=false 2>/dev/null || age-keygen 2>/dev/null)"`,
     `export TEST_ID="${id_raw##*$'\n'}"` (the same for `TEST_ID2`; both stay exported). Assert that `KEY1` and `KEY2` match the classic pattern.
   - **age 1.4 decrypt warning:** test `M1` (`:195-198`) and test `M6` (`:217-218`) call `run --separate-stderr`, as
     `:255`, `:267`, `:514` and `:532` already do, so they assert stdout exactly. Do not change `password_bundle_show`.
   - **Stubs:** each new test replaces the `age-keygen` stub for that test only. It logs argv to `$TEST_ARGV_LOG` in
     the `setup()` format, and passes `-y` on a classic identity through to `"$REAL_AGE_KEYGEN" -y`. A stub that should
     produce a classic key behaves like the real tool, stderr included:
     `out="$("$REAL_AGE_KEYGEN" -pq=false 2>/dev/null || "$REAL_AGE_KEYGEN" 2>/dev/null)" || exit $?`,
     `pub="$(printf '%s\n' "$out" | "$REAL_AGE_KEYGEN" -y)" || exit $?`, `echo "Public key: $pub" >&2`, then `$out` on
     stdout. It is classic on age 1.4.0 and on 1.1.1. A fake post-quantum identity is `AGE-SECRET-KEY-PQ-1` followed by
     bech32 characters; its stub writes `Public key: age1pq1…` to stderr, and `-y` on it prints `age1pq1` plus 1952
     bech32 characters.
   - **No-leak check** (used below): read the enrolled identity back from the Keychain stub (or, on refusal, take the
     stub's identity) and assert it appears in none of `$output`, `$stderr`, `$TEST_ARGV_LOG`, or any file under
     `$HOME`, `$K3DM_PASSWORD_BUNDLE_STATE_DIR` and `$K3DM_PASSWORD_BUNDLE_DIR`.
   - **New tests:**
     - *age 1.4 shape:* `-pq=false` gives a classic key; no flags give the fake post-quantum identity. Enrol (`FORCE=1`,
       `run --separate-stderr`) succeeds, line 1 of stdout is a classic key, the Keychain holds a new identity, and the
       argv log shows `age-keygen <-pq=false>` and no bare `age-keygen` call. No-leak check passes.
     - *age 1.1 shape:* `-pq=false` writes `flag provided but not defined: -pq` to stderr and exits 2; no flags give a
       classic key. Clear the Keychain first (`WRITE \n`, as `M1` at `:185-188` does, no `FORCE`), so the first-enrol
       Keychain rc 44 and the rc-2 fallback run together; `run --separate-stderr`. Enrol succeeds with a classic key, the argv log shows `age-keygen <-pq=false>` **before** the bare
       `age-keygen`, and neither stdout nor stderr has `flag provided` or `command failed` text. No-leak check passes.
       (Red on pre-fix: it never tries `-pq=false`.)
     - *other failure:* `-pq=false` exits 1; no flags would give a classic key. With `FORCE=1` and the seeded
       `$TEST_ID`, `run --separate-stderr`: status non-zero; the argv log has `age-keygen <-pq=false>` and no bare
       `age-keygen` call; stderr does not contain `Identity already exists`; the Keychain still returns `$TEST_ID`.
     - *both post-quantum:* `-pq=false` exits 2; no flags give the fake post-quantum identity. With `FORCE=1` and the
       seeded `$TEST_ID`, run `--separate-stderr`: status non-zero; the argv log has `age-keygen <-pq=false>`, the
       fallback `age-keygen` and `age-keygen <-y>`, and **no** `security <-i>` line; stdout is empty; stderr has the
       post-quantum message, not `Identity already exists`; the fake secret appears in none of stdout, stderr or the
       argv log or any file (no-leak check); the Keychain still returns `$TEST_ID`.
     - *not a classic key:* the stub's `-y` prints a non-`age1pq1` bad line. With `FORCE=1`, enrol fails with
       `age-keygen did not produce a classic age1 public key.` and the Keychain still returns `$TEST_ID`.
     - *add a post-quantum key:* `as_mac_host` and `export K3DM_AGENT_LOAD=0` (as `N7` at `:234-239`), so the plist
       check means something on Linux CI and nothing reaches the real `launchctl`. Seed `add one "$KEY1"` and snapshot
       `recipients`. `add two "age1pq1<1952 chars>"`
       fails with `Invalid KEY`, `post-quantum` and `password-bundle-enroll FORCE=1` in the output. `add-laptop` with
       the same key also fails with those three strings, with `recipients` and the LaunchAgent plist unchanged. A
       non-post-quantum bad key (`bad`) still says `Invalid KEY` and does **not** mention `post-quantum`. Then `add two "$KEY2"` succeeds
       (positive control).
5. **`docs/howto/service-password-travel-bundle.md`:** one sentence. With age 1.4 and newer, enrol asks for a classic
   key, because the bundle cannot mix the two kinds. A key starting `age1pq1` means the laptop should re-run enrol with
   `FORCE=1`.

### Contract readers

| Reader / writer | file:line | Change |
|---|---|---|
| enrol (writer of the key and the Keychain identity) | `scripts/plugins/password_bundle.sh:72-85` | changed (1) |
| add-recipient (reader of `KEY`) and add-laptop (calls it) | `scripts/plugins/password_bundle.sh:88-110` | message only (2) |
| publish (reader of `recipients`) | `scripts/plugins/password_bundle.sh:135` | unchanged |
| Keychain identity readers: `_password_bundle_read_identity`, `password_bundle_show` (`age -d`) | `scripts/plugins/password_bundle.sh:19,237,244` | unchanged (a classic identity decrypts as before) |
| `make password-bundle-enroll` / `-add-recipient` / `-add-laptop` | `Makefile:2552-2565` | unchanged |
| test fixtures, stubs and output asserts | `scripts/tests/plugins/password_bundle.bats:9-12,38-48,155,195-198,217-218` | changed (4) |
| CI tool check | `scripts/tests/lib/ci_setup_installs_test_tools.bats:29,33` | unchanged |
| how-to | `docs/howto/service-password-travel-bundle.md:3` | changed (5) |
| DR drill key (a separate key, not the bundle) | `docs/howto/hub-dr-drill.md:38`, `bin/dr-drill:191`, `scripts/plugins/hub_data.sh:1207` | **not** in this fix: the DR path accepts only `AGE-SECRET-KEY-1` identities, so a DR key made with plain `age-keygen` on age 1.4 is refused. Captured separately as `docs/bugs/2026-12-04-hub-dr-key-howto-makes-post-quantum-key-on-age-1-4.md` |

## Files

| File | Change |
|---|---|
| `scripts/plugins/password_bundle.sh` | enrol: `-pq=false`, fallback only on rc 2, check before the Keychain write, messages; add: post-quantum message |
| `scripts/tests/plugins/password_bundle.bats` | classic fixtures with an assert; `--separate-stderr` in M1/M6; 5 new stubbed tests |
| `docs/howto/service-password-travel-bundle.md` | one sentence |

## What NOT to do

- Do not accept `age1pq1` recipients anywhere, and do not loosen the classic pattern.
- Do not parse `age --version`. Use the flag, the rc-2 fallback, then the pattern check.
- Do not write the identity to a file, argv or the terminal. Do not change the Keychain service or account names.
- Do not change publish, show, the schedule, the DR drill or `.github/`.
- Do not commit.

## Worker gate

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
    text: Enrolment tries age-keygen -pq=false first and falls back to plain age-keygen only when that exits 2 (no -pq flag); any other failure stops enrolment.
  - id: M3
    text: A post-quantum KEY passed to add-recipient or add-laptop is refused with an Invalid KEY message naming post-quantum and telling the operator to re-enrol with FORCE=1; recipients and the LaunchAgent are unchanged.
must_not:
  - id: N1
    text: Enrolment never stores a post-quantum identity in the Keychain or prints a post-quantum key, and a refused enrolment leaves the existing Keychain identity in place.   # red on pre-fix with the both-post-quantum stub (pre-fix calls security -i and replaces $TEST_ID)
  - id: N2
    text: The bundle never gains a post-quantum recipient.   # red on the mutant that loosens line 91 to also accept age1pq1 keys
  - id: N3
    text: Enrolment never shows a generated identity (classic or post-quantum) on stdout, stderr, argv or in a file, including on the fallback and refusal paths.   # red on the mutant that echoes $identity to stderr on the fallback path, and on the one that echoes it on the refusal path
interface:
  - enrol output format unchanged (key on line 1, then the add-laptop hint); Keychain service/account unchanged
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: Claude runs password_bundle.bats outside the sandbox on m4 (age 1.4.0) under bash 5 and bash 3.2 - all pass; the new tests are red on pre-fix password_bundle.sh (age 1.1 shape, both post-quantum, add a post-quantum key at least); mutants each make a named test red - drop -pq=false, fall back on any non-zero rc, drop the pattern check before the Keychain write, accept age1pq1 at line 91, echo $identity to stderr on the fallback path, echo it on the refusal path, 2>&1 on the -pq=false call and on the fallback call; then CI (age 1.1.1) green on every check-run of the pushed head
    intent: "Proves before release that a laptop with the current age can enrol and be added to the travel bundle, that a post-quantum key can never get into the bundle and break publishing, and that a failed enrolment never shows or loses your identity."
```
