# machine-secrets: a wrong passphrase "decrypts" about 1 time in 256 (flaky BATS test 18)

**Status:** LANDED — `69405606` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-machine-secrets-v2`, Luna + 2 correction resumes: stream-mode last-record regression, bare-digest trailer test); offline-verified by Claude (bats 35/35 bash 5 and 3.2, must_not red on pre-fix, 7/7 named mutants killed, E2 LibreSSL<->OpenSSL interop and E3 real throwaway keychains pass)
**Worker:** Luna
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "Approve, Fable only (Recommended)" (answer to: approve wave 1 intents and dispatch all three to Luna with Fable's blind review only, Neon skipped because this session's Keychain is locked)
**Review:** Fable blind (NEEDS FIXES, folded in rev 2); Neon skipped by operator 2026-12-01 (Keychain locked in Claude's session; review later)
**Operator decisions:** 2026-12-01 — "Accept both as you suggested": header-less (older) transfer files are refused with the export-again hint; the in-file SHA-256 digest is accepted (no keyed MAC)
**Priority:** P3 (test-only flake about 0.4% per run; the import still fails safe)
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — Unauthenticated CBC decryption causes 1-in-256 flaky test failures and relies on payload format rejection rather than cryptographic integrity to catch wrong keys or tampering
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation")
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** pre-existing (`bin/k3dm-machine-secrets` import, unauthenticated `openssl enc -aes-256-cbc`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** none above threshold (grep of docs/bugs for "wrong passphrase", "could not decrypt", "padding": no match on this symptom; vector store unreachable)

## Symptom

CI run 45690716068 (`88d86c23`, docs-only commit), shard 4: `not ok 18 machine secrets: wrong passphrase does not modify keychain or
delete file`, at `scripts/tests/bin/machine_secrets.bats:318`: `[[ "$output" == *'could not decrypt'* ]]` failed. The same test passed
3/3 locally on M4 the same day and on CI for `f04e5a41`; neither the script nor the test changed since v1.44.0 (`46ec5b36`).

## Cause

The import decrypts with `openssl enc -d -aes-256-cbc -pbkdf2` (`bin/k3dm-machine-secrets:184`). CBC has no integrity check: with a
wrong key, openssl rejects the output only when the final block's PKCS#7 padding is invalid, and a random block has valid padding about
1 time in 256. The salt is random per encryption, so the test hits that case nondeterministically: openssl exits 0, `could not decrypt`
is never printed, and the garbage plaintext goes to the record loop.

## Why it stays safe today

The garbage almost never forms a line of three tab-separated fields matching the name and hex patterns (`:189-194`), so it is
`rejected (bad name)`, the import exits 1, the file is kept, and nothing is added to the Keychain — which is what the rest of test 18
asserts. The weakness is broader than the test: a tampered or truncated transfer file is likewise not detected as such.

## Proposed fix (for triage)

Make a wrong key fail deterministically: `export` writes a fixed first plaintext line (e.g. `# k3dm machine-secrets v1`) inside the
encryption; `import` treats a missing or different first line as `could not decrypt`. Optionally add an HMAC over the ciphertext for
tamper detection. Then test 18 is deterministic; add a test that a file encrypted without the header is refused with `could not
decrypt`, and decide whether older header-less transfer files (transient by design) need a one-release fallback.

## Proven behaviour before the fix (Claude, m4-air, 2026-12-01, read-only, throwaway passphrases)

Scratch copy only: `HOME` and `TMPDIR` in a scratch directory, a stub `security` on `PATH` that logs its stdin, test
passphrases `test passphrase` / `wrong passphrase` (the strings of `machine_secrets.bats:11,314`). The real Keychain was
not touched.

- **Which openssl runs.** `bin/k3dm-machine-secrets:169,184` call bare `openssl`, so the first one on `PATH` wins. On
  m4-air that is `/opt/homebrew/opt/openssl/bin/openssl`, then `/opt/homebrew/bin/openssl` (OpenSSL 4.1.0, 23 Oct 2026),
  then `/usr/bin/openssl` (LibreSSL 3.3.6). A new Mac before Homebrew, or a BSD-first `PATH`, gets LibreSSL.
- **CI openssl.** CI runs bats on `ubuntu-24.04` (`.github/workflows/ci.yml:47,105`). The runner log does not print its
  openssl version, so E1 makes the test print `openssl version` to fd 3 (see Acceptance), and M1 passing in CI proves
  the digest parse with that build.
- **Interop.** At `-pbkdf2 -iter 200000`, a file written by OpenSSL 4.1.0 decrypts with LibreSSL 3.3.6 and the reverse,
  byte-identical.
- **Wrong key accepted.**
  - Encrypting `svc\tacct\t74657374\n` with the right passphrase and decrypting with the wrong one exits 0 after 423
    tries at 200000 iterations (Homebrew OpenSSL, 29 s); after 51 (OpenSSL) and 68 (LibreSSL) at 1000 iterations.
  - The resulting 48-byte file decrypts with `wrong passphrase` with exit 0 on **both** builds; the base64 is in
    Acceptance N1.
  - The current import on it prints `rejected (bad name)`, then `one or more items failed`, exit 1, file kept. It never
    prints `could not decrypt`: this is the CI flake in test 18.
- **Tamper, current format.** A two-record v1 file with byte 16 flipped (0-based) decrypts with the right passphrase
  with exit 0. Import rejects the garbled first record but **sends the second record to `security -i`**.
- **Tamper, v2 format** (2 records `svc\tacct\t74657374\n` and `svc\tacct2\t74657374\n`; 137-byte plaintext, 160-byte
  file; single-byte XOR 0x01 at a 0-based file offset):

  | Offset | openssl | Header | Trailer | Digest | What catches it |
  |---|---|---|---|---|---|
  | 15 (salt) | exit 1 | | | | openssl itself |
  | 16 | exit 0 | broken | ok | match | only the header check |
  | 48 | exit 0 | ok | ok | mismatch | only the digest compare |
  | 64 | exit 0 | ok | broken | | the trailer check |

  This agrees with Fable's measurements.
- **Keyed MAC.** There is no keyed MAC that takes a single call and works on both builds:
  - `openssl enc -aes-256-gcm` fails on both builds (OpenSSL 4.1.0: `enc: AEAD ciphers not supported`; LibreSSL 3.3.6:
    `bad decrypt`).
  - LibreSSL 3.3.6 `dgst` takes an HMAC key only on argv (`-hmac key`, `-macopt`).
  - OpenSSL 4.1.0 `dgst -help` also lists `-hmac-env val` and `-hmac-stdin`. `-hmac-env` gave the same HMAC as `-hmac`
    in a capture with a throwaway key.
  - An HMAC built from two stdin-fed `dgst -binary` calls might work on both builds, but is untested.
  - Most importantly, a MAC keyed from the passphrase adds nothing against someone who has the passphrase, and without
    it they cannot forge a valid digest either (see Fix).
- **Digest output format.** `openssl dgst -sha256` from stdin prints `SHA2-256(stdin)= <hex>` on OpenSSL 4.1.0 and bare
  `<hex>` on LibreSSL 3.3.6. Take the last whitespace-separated field.
- **Passphrase today.** It goes in as `-pass fd:N` (tty, `:31-46`; the fd is a single-use process substitution, `:44`) or
  as `-pass file:PATH` (`:32-33`). It is never on argv. Record values reach `security` only on stdin (`:199`).

## Fix

The plaintext inside the encryption becomes a framed **v2 transfer file**:

```
# k3dm-machine-secrets v2\n
<service>\t<account>\t<hex>\n      (zero or more records)
# sha256 <64 lowercase hex>\n
```

The trailer's hex is the SHA-256 of the record bytes: every record line including its `\n`, and the empty string for
zero records. A record's service and account must match `^[A-Za-z0-9._:/@+-]+$` (`:190`), so a record never starts
with `#`.

**Export** (file mode, inside the existing `set +e` block, `:165-171`):
1. `digest="$(printf '%s\n' "$plaintext" | openssl dgst -sha256)"`, then keep the last field with
   `digest="${digest##* }"`.
2. If `digest` does not match `^[0-9a-f]{64}$` (pattern held in a variable), unset the plaintext, re-enable `set -e`,
   and fail with `could not encrypt`: non-zero exit, no file written.
3. Otherwise pipe `printf '# k3dm-machine-secrets v2\n%s\n# sha256 %s\n' "$plaintext" "$digest"` into the unchanged
   `openssl enc` call. Options, umask, the refusal to overwrite and the messages stay unchanged.

Stream mode (`:168`) is **unchanged** and sends bare records. Its separate gap (an ssh drop mid-stream can leave a
truncated record that is still written) is out of scope here and captured in
`docs/bugs/2026-12-01-machine-secrets-stream-import-writes-truncated-record.md`.

**Import** (file mode, `:184-187`). Decrypt **exactly once** into `p="$(openssl enc -d …)"`. Command substitution
strips the trailing `\n`. Then check, in order, using bash builtins only:
1. openssl exited 0.
2. The header: `first="${p%%$'\n'*}"` must equal `# k3dm-machine-secrets v2`.
3. The trailer: `last="${p##*$'\n'}"` must match `trailer_re='^# sha256 [0-9a-f]{64}$'`, written as
   `[[ $last =~ $trailer_re ]]`. If `p` has no `\n` at all (a one-line plaintext), `first` and `last` are both the
   whole of `p`, and this step fails.
4. The records: `rest="${p#*$'\n'}"`.
   - If `rest` contains `\n`, then `body="${rest%$'\n'*}"$'\n'`.
   - Otherwise there are zero records (header and trailer only) and `body=''`.
5. The digest: `printf '%s' "$body" | openssl dgst -sha256`, take the last field, and it must equal `${last#'# sha256 '}`.

Any failure:
- prints the existing line `could not decrypt` (`:185`, stderr);
- then prints `could not decrypt (wrong passphrase, damaged file, or a file exported by an older k3d-manager: update
  k3d-manager on the old Mac and export again)` (stderr, via `error`, `:186`);
- exits 1 and keeps the file;
- has not called `security` or parsed any record.

Only after all five checks pass does the existing record loop run, over `body`. It is fed by process substitution,
`done < <(printf '%s' "$body")`, not a here-string. The **existing export here-string at `:67`** (`parse_password_hex`,
which reads `security -g` output holding a secret) changes the same way, to `< <(printf '%s\n' "$output")`.
`import --in -` (`:183`) is **unchanged** (see the stream bug above).

**Legacy header-less files are refused** (recommended; operator question 1). Transfer files are transient, and a
successful import deletes the file (`:213`).

What the framing gives:
- **Wrong key:** fails deterministically; a false accept needs garbage equal to the 25-byte header, about 2^-200.
- **Damage:** truncation and corruption are always caught.
- **Tampering without the passphrase:** a single-byte flip is caught by the header, trailer or digest check (table
  above). More generally, any change to the ciphertext garbles at least one whole block, which nobody can control
  without the key. Not a formal MAC.

## Files

| File | Change |
|---|---|
| `bin/k3dm-machine-secrets` | v2 framing in export (file mode), the checks in import (file mode), record loop fed by process substitution (`:205`), `parse_password_hex` here-string (`:67`) changed to process substitution |
| `scripts/tests/bin/machine_secrets.bats` | new helper `encrypt_v2 <out> <records>` built on `$REAL_OPENSSL` (records via stdin, `-pass file:$K3DM_SECRETS_PASSPHRASE_FILE`). It replaces the direct v1 fixture writers at `:285`, `:296`, `:304`, `:326`, `:337`, `:347` and `:389`. `:313` (test 18) becomes N1, using the embedded fixture. New tests: see Acceptance |
| `docs/howto/machine-setup.md` | in "Copy secrets from the old machine" (`:76`), one sentence: an import refuses a transfer file exported by an older k3d-manager; update the old Mac's checkout and export again |

No binary file is added: the N1 fixture is embedded in the test as base64 and decoded with
`"$REAL_OPENSSL" base64 -d -A`. Its round trip was checked with `/usr/bin/openssl`.

## Contract readers

The transfer file format (plaintext inside the encryption). Found by `git grep -n "machine-secrets\|aes-256-cbc"`,
2026-12-01, plus the review:

| Location | Role | Change |
|---|---|---|
| `bin/k3dm-machine-secrets:169` | **writer** (export, file mode) | writes v2 |
| `bin/k3dm-machine-secrets:184-187` | **reader** (import, file mode) | requires v2 |
| `bin/k3dm-machine-secrets:98,103` (`pull` → `export --stream` piped into `import --in -`) | stream writer and reader | unchanged: bare records (stream gap: see the stream bug) |
| `bin/k3dm-machine-setup:471` | calls `pull` | unchanged |
| `Makefile:2539-2545` | runs export and import | unchanged (covered by bats `:195`) |
| `scripts/tests/bin/machine_secrets.bats:285,296,304,313,326,337,347,389` | **writers** of v1 fixtures | `encrypt_v2`, or the embedded fixture for `:313` |
| `scripts/tests/host/machine_secrets_real_keychain.bats:61-63` | export then import against a real throwaway keychain | unchanged and format-agnostic. Claude runs it at verify (E3): it is the only round trip through the real `security` |
| `scripts/tests/bin/machine_setup.bats:304` | stub `k3dm-machine-secrets` | unchanged |
| `docs/howto/machine-setup.md:76` | describes the file workflow | one sentence added |
| `docs/plans/v1.43.12-machine-secrets-copy.md:33` | historical spec | unchanged |

## What NOT to do

- Do not put the passphrase, a key derived from it, a record value or a digest on any command line: no `-hmac`, no
  `-macopt`, no `-pass pass:`. Data goes into openssl on stdin; the passphrase stays `-pass fd:` or `-pass file:`.
- **Decrypt exactly once.** The tty passphrase fd (`:44`) is single-use; a second `openssl enc -d` would read an empty
  passphrase.
- Do not use a here-string (`<<<`) or a heredoc for plaintext or for `security` output. Bash 3.2 always backs them with
  a temp file, and bash 5.3 does for large input. Use `< <(printf …)`. Never write decrypted plaintext to disk.
- Frame handling uses bash builtins only (parameter expansion, `printf`, `read`, `[[ ]]`); no `mapfile` (bash 3.2). The
  only new external command is `openssl dgst -sha256`, with data on stdin.
- Do not parse or import any record before all five import checks have passed.
- Do not change the cipher, `-pbkdf2 -iter 200000`, or the stream protocol. Do not add a dependency (`age`, Python,
  `shasum`). Do not print the digest.
- Do not touch the real Keychain in tests (the `test_helpers.bash` tripwire stays). Use only test values.
- Do not add a fallback that accepts header-less files unless the operator chooses it (question 1).

## Acceptance

```yaml
must:
  - id: M1
    text: "round trip: export --role hub --out F with a fixture keychain of 3 records, then import --in F with the same passphrase copies all 3 (security -i stdin: 3 add-generic-password lines), exit 0, F deleted; the test prints '# openssl: $(openssl version)' to fd 3 so the CI log records the build"
  - id: M2
    text: "the plaintext of an exported file (decrypted in the test with $REAL_OPENSSL) starts with the exact line '# k3dm-machine-secrets v2' and ends with '# sha256 <hex>', where hex = SHA-256 of the record lines including each \\n"
  - id: M3
    text: "stream mode unchanged: import --in - with bare records still copies them (existing M6/M8 tests stay green: positive control that the frame gate is file-mode only)"
  - id: M4
    text: "a v2 file with zero records (header + '# sha256 ' + SHA-256 of the empty string) is refused with 'the transfer file holds no records; it was kept' and no security -i call (test :388 via encrypt_v2)"
  - id: M5
    text: "regression guard: no record value (74657374), passphrase text or 64-hex digest appears in any openssl or security argv (OPENSSL_LOG, SECURITY_LOG) during export or import; existing N1 :323 extended to export and the dgst call. Named mutant: digest with 'openssl dgst -sha256 -hmac <passphrase>' must turn it red"
  - id: M6
    text: "the diff adds no external command other than 'openssl dgst -sha256' fed on stdin, no mapfile, no here-string or heredoc carrying plaintext, and :67 and :205 use process substitution (Claude diff review)"
must_not:
  - id: N1
    text: "the embedded fixture (base64 U2FsdGVkX1/Dr7IMjcv7NhmULhHhmETF0kKZNYrpIM+Rhki0MPGkUSj9mZDhfshS, 48 bytes; made by Claude on m4-air 2026-12-01 with Homebrew OpenSSL 4.1.0, 423 tries, -pbkdf2 -iter 200000, plaintext svc\\tacct\\t74657374\\n under 'test passphrase'), imported with 'wrong passphrase': output lacks 'could not decrypt', or contains 'rejected', or security -i receives any line, or the file is deleted. Fixture guard first: $REAL_OPENSSL enc -d with 'wrong passphrase' exits 0 on it. Pre-fix red: prints 'rejected (bad name)', no 'could not decrypt'"
  - id: N2
    text: "the 2-record v2 file of the table above, byte at 0-based offset 48 XOR 0x01, imported with the right passphrase: any security -i line, or no 'could not decrypt'. Guards: cmp shows the file changed; $REAL_OPENSSL decrypts the tampered file with exit 0 and its plaintext still has the exact header and a well-formed trailer (so only the digest compare can catch it); the untampered copy imports (positive control). Second case: offset 16 (header broken). Pre-fix red: records reach security -i"
  - id: N3
    text: "a header-less v1 file (bare records) encrypted with the right passphrase is imported (any security -i line) or not refused with 'could not decrypt'. Pre-fix red: it imports"
  - id: N4a
    text: "a v2 plaintext with the trailer line removed, encrypted with the right passphrase: any security -i line or no 'could not decrypt'. Pre-fix red: records imported"
  - id: N4b
    text: "a v2 plaintext whose trailer is well-formed but carries the SHA-256 of different records: any security -i line or no 'could not decrypt'. Pre-fix red: records imported"
  - id: N6
    text: "valid records and a valid trailer, but first line '# k3dm-machine-secrets v1' (case a), or no header line at all (case b): any security -i line or no 'could not decrypt'. Pre-fix red: records imported. This is the case that kills the 'drop the header check' mutant"
  - id: N7
    text: "export with a stub openssl on PATH whose 'dgst' exits 1 with no output (enc delegated to $REAL_OPENSSL): export exits 0, or a file exists at --out. Pre-fix red: pre-fix export never calls dgst, so it exits 0 and writes the file"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, N1, N2, N3, N4a, N4b, N6, N7]
    kind: offline
    intent: "the machine-secrets tests run under bash 5 and bash 3.2: a wrong passphrase, a damaged file, a cut-off file, a file with a wrong checksum and a file from an older version are always refused as 'could not decrypt' with nothing added to the Keychain; an export that cannot compute its checksum writes no file; a normal export and import still copies every secret; the SSH pull still works; no secret, passphrase or checksum shows up on a command line"
    how: "env -i bats scripts/tests/bin/machine_secrets.bats under bash 5 and bash 3.2 (Claude, outside the sandbox), and CI on ubuntu-24.04. must_not red on pre-fix (new tests against the pre-fix script via MACHINE_SECRETS_SOURCE). Named mutants: drop the header check (N6 red); drop the trailer-format check (N4a red); drop the digest compare (N2 offset 48, N4b red); run the record loop before the checks (N2 red); digest without each record's final \\n (M2 red, and encrypt_v2 imports fail); skip the export digest check (N7 red); -hmac on argv (M5 red)"
  - id: E2
    proves: [M1]
    kind: offline
    intent: "a transfer file exported with Homebrew OpenSSL imports on a Mac that only has Apple's LibreSSL, and the other way round"
    how: "Claude at verify on m4-air: export with /usr/bin first on PATH, import with /opt/homebrew/bin first, and the reverse; scratch HOME and stub security; record versions, host and date"
  - id: E3
    proves: [M1]
    kind: offline
    intent: "an export and import through the real macOS Keychain tool, using throwaway keychains, still copies every value exactly"
    how: "Claude at verify: scripts/tests/host/machine_secrets_real_keychain.bats (throwaway keychains, never the login keychain)"
  - id: E4
    proves: [M6]
    kind: offline
    intent: "Claude reads the change and confirms it adds no new tool, never puts plaintext in a temp file, and decrypts once"
    how: "Claude diff review against What NOT to do"
interface:
  - "bin/k3dm-machine-secrets export --role R [--out FILE] | import --in FILE|- (CLI unchanged). Transfer file v2 plaintext: '# k3dm-machine-secrets v2\\n', records '<service>\\t<account>\\t<hex>\\n', '# sha256 <64 lowercase hex>\\n' over the record bytes. Import failure: stderr 'could not decrypt' then 'could not decrypt (wrong passphrase, damaged file, or a file exported by an older k3d-manager: update k3d-manager on the old Mac and export again)', exit 1. Export digest failure: 'could not encrypt', non-zero, no file"
```

## Worker environment

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network in the sandbox; openssl is local.
- Run `bats scripts/tests/bin/machine_secrets.bats`. If the sandbox blocks something, say exactly what, and Claude reruns
  it outside the sandbox.

## Definition of done (worker)

1. Report the bats command, its exit code and every failing line.
2. For each `must_not`: break the guard, show its test red, restore, show green. List any that stayed green.
3. Commit on the task branch only; list every choice this spec did not decide.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

Fable blind review of rev 1: **NEEDS FIXES**. All findings were taken; Claude rechecked every cited line and measured the
tamper offsets itself.

1. **Blocker, header mutant survived:** taken. N6 added (a `v1` header line, and no header line, each with valid records
   and trailer). The "drop the header check" mutant now maps to N6.
2. **Blocker, N2 missed the digest compare:** taken. N2 flips 0-based offset 48 (measured: header and trailer intact,
   digest mismatch), with guards, and keeps offset 16 as a second case. N4 is split into N4a (trailer missing) and N4b
   (wrong hex). The offset table is in the proofs.
3. **Export could write an unimportable file:** taken. The digest must match `^[0-9a-f]{64}$`, else `could not encrypt`
   with no file. N7 added (stub `dgst` fails).
4. **Keyed-MAC claim overstated:** taken. Reworded: no single-call keyed MAC common to both builds, and a
   passphrase-keyed MAC adds nothing. Recorded that OpenSSL 4.1.0 has `-hmac-env` and `-hmac-stdin` (`-hmac-env`
   captured). CI's openssl version is recorded through M1's fd 3 line.
5. **Plaintext on disk through here-strings:** taken. Process substitution is required at `:205` and `:67`, and is in
   What NOT to do.
6. **N5 saw only openssl and security argv:** taken. Builtins-only frame handling is M6, checked by E4.
7. **Single-use tty passphrase fd:** taken. "Decrypt exactly once" is in What NOT to do.
8. **Contract readers:** taken. Added `scripts/tests/host/machine_secrets_real_keychain.bats:61-63` (E3, run by Claude
   at verify) and `scripts/tests/bin/machine_setup.bats:304`.
9. **Nits:** taken. Name regex at `:190`, stream print at `:168`, delete-on-success at `:213`; the "no final newline"
   mutant now maps to M2 and the `encrypt_v2` imports.
10. **Ambiguities:** taken. Exact expansions, the one-line and zero-record cases, the trailer regex held in a variable,
    the trailer ending in `\n`, the exact failure lines, their stream (stderr) and exit 1, `encrypt_v2` on
    `$REAL_OPENSSL`, and no `mapfile`. The binary-fixture question went away: the fixture is pre-generated and embedded
    as base64, so there is no loop for the worker and no binary file for the pre-commit hook.
11. **Stream gap:** taken as out of scope. The "unchanged" lines cite
    `docs/bugs/2026-12-01-machine-secrets-stream-import-writes-truncated-record.md`.
12. **N5 was green on pre-fix:** taken. Moved to must as M5 (regression guard, with a named mutant).

## Operator questions (before intents)

1. **Legacy header-less files:** refuse with the "export again" message (recommended: transfer files are transient and
   deleted on success), or accept them for one release with a warning?
2. **Keyed MAC:** accept the in-file SHA-256 digest (recommended)? It catches a wrong passphrase, damage, truncation and
   blind tampering with no new dependency, and a passphrase-keyed MAC would add nothing against someone who has the
   passphrase. A true keyed MAC with a separate key could go in as an ideas row.
