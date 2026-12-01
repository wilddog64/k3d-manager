# machine-secrets: a wrong passphrase "decrypts" about 1 time in 256 (flaky BATS test 18)

**Status:** OPEN — captured 2026-11-25; fix spec written 2026-12-01 (rev 1, Claude), blind review (Fable + Neon) then intents
**Worker:** Luna
**Intent approved:** pending
**Priority:** P3 (test-only flake about 0.4% per run; the import still fails safe)
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — Unauthenticated CBC decryption causes 1-in-256 flaky test failures and relies on payload format rejection rather than cryptographic integrity to catch wrong keys or tampering
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation")
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** pre-existing (`bin/k3dm-machine-secrets` import, unauthenticated `openssl enc -aes-256-cbc`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-25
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

## Proven behaviour before the fix (Claude, m4-air, 2026-12-01T11:53Z, read-only, throwaway passphrases)

Scratch copy only: `HOME` and `TMPDIR` in a scratch directory, a stub `security` on `PATH` that logs its stdin, test
passphrases `test passphrase` / `wrong passphrase` (the same strings as `machine_secrets.bats:11,314`). The real
Keychain was not touched.

- **Which openssl the script runs.** `bin/k3dm-machine-secrets:169,184` call bare `openssl`, so the first one on `PATH`
  wins. On m4-air: `/opt/homebrew/opt/openssl/bin/openssl` and `/opt/homebrew/bin/openssl` (OpenSSL 4.1.0, 23 Oct 2026),
  then `/usr/bin/openssl` (LibreSSL 3.3.6). A new Mac before Homebrew, or a BSD-first `PATH`, gets LibreSSL.
- **Interop.** At `-pbkdf2 -iter 200000`, a file written by OpenSSL 4.1.0 decrypts with LibreSSL 3.3.6 and the reverse,
  byte-identical plaintext.
- **Wrong key accepted.** Encrypting `svc\tacct\t74657374\n` with the right passphrase and decrypting with the wrong one
  exits 0 after 423 tries at 200000 iterations (Homebrew OpenSSL, 29 s); at 1000 iterations after 51 (OpenSSL) and
  68 (LibreSSL). This matches the 1-in-256 padding estimate.
- **Current import on that file** (wrong passphrase): prints `rejected (bad name)` and `one or more items failed`, exit 1,
  file kept. It never prints `could not decrypt`. That is the CI flake in test 18.
- **Tamper.** A 64-byte file holding two records, with byte 16 flipped (the first ciphertext block), decrypts with the
  right passphrase with exit 0. Import rejects the garbled first record but **sends the second record to `security -i`**:
  a damaged file is partly imported, and is not reported as damaged.
- **No keyed MAC without argv exposure.** `openssl enc -aes-256-gcm` fails on both builds (OpenSSL 4.1.0: `enc: AEAD
  ciphers not supported`; LibreSSL 3.3.6: `bad decrypt`). `openssl dgst` takes an HMAC key only as `-hmac key` or
  `-macopt` on argv (LibreSSL usage text), so a passphrase-derived MAC key would be visible to `ps`. An unkeyed
  `openssl dgst -sha256` from stdin works on both builds, but the output format differs: OpenSSL 4.1.0 prints
  `SHA2-256(stdin)= <hex>`, LibreSSL prints `<hex>`. Take the last whitespace-separated field.
- **Passphrase today.** It is passed as `-pass fd:N` (from the tty, `:31-46`) or `-pass file:PATH`
  (`K3DM_SECRETS_PASSPHRASE_FILE`, `:32-33`). It is never on argv. Record values reach `security` only on stdin (`:199`).

## Fix

The plaintext inside the encryption becomes a framed **v2 transfer file**:

```
# k3dm-machine-secrets v2
<service>\t<account>\t<hex>        (zero or more records, each ending in \n)
# sha256 <64 lowercase hex>
```

- **Header:** the first line is exactly `# k3dm-machine-secrets v2`.
- **Trailer:** the last line is `# sha256 ` followed by the SHA-256 of the record bytes: everything between the header
  line and the trailer line, every record including its `\n`, and nothing for zero records.
- **No collision with records:** a record's service and account must match `^[A-Za-z0-9._:/@+-]+$` (`:189`), so a record
  can never start with `#`, and the frame lines can never be taken for records.

**Export** (file mode, `:166-170`): compute the digest by piping the record lines into `openssl dgst -sha256` on
stdin, and take the last field. Then pipe header + records + trailer into the same `openssl enc` call as today. The
exact openssl options, the output file mode (umask 077), the refusal to overwrite and the messages stay unchanged. Stream
mode (`--stream`, `:167-168`) is **unchanged**: it sends bare records over ssh to `import --in -`.

**Import** (file mode, `:184-187`):
1. Decrypt into the shell variable as today.
2. Then check, in order:
   - openssl exited 0;
   - line 1 is the exact header;
   - the last line matches `^# sha256 [0-9a-f]{64}$`;
   - the SHA-256 of the lines between them equals the trailer hex.
3. Any failure prints the existing `could not decrypt` line, then `could not decrypt (wrong passphrase, damaged file, or
   a file exported by an older k3d-manager: update k3d-manager on the old Mac and export again)`. It exits 1 and keeps
   the file. **No record is parsed and `security` is never called** before every check has passed.
4. Only then run the existing record loop (`:188-205`) on the record lines.

`import --in -` (stream, `:183`) is **unchanged** and still reads bare records.

**Legacy header-less files are refused** (recommended; operator question 1). Transfer files are transient: export, copy
and import happen in one sitting, and a successful import deletes the file (`:215`). The new message tells the operator
what to do.

What this gives:
- **Wrong key:** fails deterministically. A false accept needs 25 garbage bytes that equal the header, about 2^-200.
- **Damage:** corruption and truncation are always caught.
- **Blind tampering:** caught. Any ciphertext change garbles at least one whole block, so the header or the digest
  stops matching.

It is **not** a formal MAC: an attacker who knows the plaintext is not formally excluded. A keyed MAC needs a tool that
keeps the key off argv (operator question 2).

## Files

| File | Change |
|---|---|
| `bin/k3dm-machine-secrets` | v2 framing in export (file mode only) and the checks in import (file mode only), as above |
| `scripts/tests/bin/machine_secrets.bats` | existing tests that build encrypted fixtures with `openssl enc` directly write header-less (v1) plaintext and must use a new `encrypt_v2` helper instead: `:285` (import writes only to stdin), `:296` and `:304` (M2), `:326` (N1), `:337` (N2), `:347` (N3), `:389` (no records). `:313` (test 18) is replaced by the deterministic fixture test below. New tests: see Acceptance |
| `scripts/tests/fixtures/machine_secrets/wrong-key-valid-padding.enc` (new, binary, about 48 bytes) | generated, not hand-made: loop `printf 'svc\tacct\t74657374\n' \| openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass file:<'test passphrase\n'>` until `openssl enc -d … -pass file:<'wrong passphrase\n'>` exits 0, expected about 256 tries. Record host, date, openssl version and the try count in a comment in the test. It holds only the test value `74657374` ("test"), no real secret |
| `docs/howto/machine-setup.md` | in "Copy secrets from the old machine" (`:76`), one sentence: an import refuses a transfer file exported by an older k3d-manager; update the old Mac's checkout and export again |

## Contract readers

The transfer file format (plaintext inside the encryption), by `git grep -n "machine-secrets\|aes-256-cbc"`, 2026-12-01:

| Location | Role | Change |
|---|---|---|
| `bin/k3dm-machine-secrets:169` | **writer** (export, file mode) | writes v2 |
| `bin/k3dm-machine-secrets:184-187` | **reader** (import, file mode) | requires v2 |
| `bin/k3dm-machine-secrets:98,103` (`pull` → `export --stream` piped into `import --in -`) | stream writer and reader | unchanged: bare records |
| `bin/k3dm-machine-setup:471` | calls `pull` (stream) | unchanged |
| `Makefile:2539-2545` (`machine-secrets-export`, `machine-secrets-import`) | calls export and import | unchanged; test `:195` already covers it |
| `scripts/tests/bin/machine_secrets.bats:285,296,304,313,326,337,347,389` | **writers** of v1 fixtures | change to `encrypt_v2` (or the fixture file for `:313`) |
| `docs/howto/machine-setup.md:76` | describes the file workflow | one sentence added |
| `docs/plans/v1.43.12-machine-secrets-copy.md:33` | historical spec | unchanged (history) |

No other repository reads the file. There is no lib-foundation copy.

## What NOT to do

- Do not put the passphrase, a key derived from it, a record value or a digest on any command line: no `-hmac`, no
  `-macopt`, no `-pass pass:`. Data goes into openssl on stdin; the passphrase stays `-pass fd:` or `-pass file:`.
- Do not change the cipher, `-pbkdf2 -iter 200000`, or the stream protocol, and do not add a dependency (`age`, Python,
  or `shasum`, which is not used today).
- Do not parse or import any record before the header and the digest have both been checked.
- Do not write decrypted plaintext to disk. Do not print the digest.
- Do not touch the real Keychain in tests (the tripwire in `test_helpers.bash` stays). Do not use real secrets in
  fixtures.
- Do not add a fallback that accepts header-less files unless the operator chooses it (question 1).

## Acceptance

```yaml
must:
  - id: M1
    text: "round trip: export --role hub --out F with a fixture keychain of 3 records, then import --in F with the same passphrase copies all 3 records (security -i stdin has 3 add-generic-password lines), exits 0 and deletes F"
  - id: M2
    text: "the decrypted plaintext of an exported file starts with the exact line '# k3dm-machine-secrets v2' and ends with '# sha256 <hex>', where hex equals SHA-256 of the record lines (checked by decrypting with the real openssl in the test)"
  - id: M3
    text: "stream mode is unchanged: import --in - with bare records (no header) still copies them (existing M6/M8 tests stay green: positive control that the header gate is file-mode only)"
  - id: M4
    text: "a v2 file with zero records is refused with 'the transfer file holds no records; it was kept' and no security -i call (the existing test :388 rewritten with encrypt_v2)"
must_not:
  - id: N1
    text: "the committed fixture wrong-key-valid-padding.enc, imported with passphrase 'wrong passphrase', reaches the record loop: output lacks 'could not decrypt', or contains 'rejected', or security -i receives any line, or the file is deleted. The test first asserts that the real openssl decrypts the fixture with the wrong passphrase with exit 0 (fixture guard). Pre-fix red: prints 'rejected (bad name)', no 'could not decrypt' (proven above)"
  - id: N2
    text: "a v2 file (2 records) with byte 16 flipped, imported with the right passphrase, sends any line to security -i or omits 'could not decrypt'. The test asserts the flip changed the file (cmp fails) and that the untampered copy imports (positive control). Pre-fix red: the second record reaches security -i (proven above on a v1 file; on pre-fix code a v2 file's records also pass the loop)"
  - id: N3
    text: "a header-less (v1) file encrypted with the right passphrase is imported (any security -i line) or is not refused with 'could not decrypt'. Pre-fix red: it imports"
  - id: N4
    text: "a v2 file whose trailer is missing (plaintext truncated before the last line), or whose trailer hex is wrong, sends any line to security -i or omits 'could not decrypt'. Pre-fix red: records are imported"
  - id: N5
    text: "a record value (74657374), the passphrase text, or a 64-hex digest appears in any openssl or security argv (OPENSSL_LOG, SECURITY_LOG) during export or import. Regression guard, green on pre-fix by design (existing N1 :323 extended to export and to the digest call). Named mutant: compute the digest with 'openssl dgst -sha256 -hmac <passphrase>'"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    kind: offline
    intent: "the machine-secrets tests run under bash 5 and bash 3.2: a wrong passphrase, a damaged file, a cut-off file and a file from an older version are always refused as 'could not decrypt' with nothing added to the Keychain; a normal export and import still copies every secret; the SSH pull still works; no secret, passphrase or checksum ever shows up on a command line"
    how: "env -i bats scripts/tests/bin/machine_secrets.bats under bash 5 and bash 3.2 (Claude, outside the sandbox); must_not red on pre-fix (new tests against the pre-fix script via MACHINE_SECRETS_SOURCE); named mutants: drop the header check (N1, N3 red), drop the digest compare (N2, N4 red), run the record loop before the checks (N2 red), digest over bytes without the final newline (M1 red), -hmac on argv (N5 red)"
  - id: E2
    proves: [M1]
    kind: offline
    intent: "a transfer file exported with Homebrew OpenSSL imports on a Mac that only has Apple's LibreSSL, and the other way round"
    how: "Claude at verify on m4-air: export with PATH=/usr/bin first, import with /opt/homebrew/bin first, and the reverse; scratch HOME and stub security; record versions, host and date"
interface:
  - "bin/k3dm-machine-secrets export --role R [--out FILE] | import --in FILE|- (CLI unchanged); transfer file v2 plaintext: header '# k3dm-machine-secrets v2', records '<service>\\t<account>\\t<hex>\\n', trailer '# sha256 <64 lowercase hex>' over the record bytes; failure message contains 'could not decrypt'"
```

## Worker environment

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network in the sandbox; openssl is local, so the fixture loop runs
  there (budget about a minute; at 200000 iterations each try takes about 0.07 s).
- Run `bats scripts/tests/bin/machine_secrets.bats`. If the sandbox blocks something, say exactly what, and Claude reruns
  it outside the sandbox.

## Definition of done (worker)

1. Report the bats command, its exit code and every failing line.
2. For each `must_not`: break the guard, show its test red, restore, show green. List any that stayed green.
3. Record the fixture's generation details (host, date, openssl version, try count) in the test comment.
4. Commit on the task branch only; list every choice this spec did not decide.

## Operator questions (before intents)

1. **Legacy header-less files:** refuse with the "export again" message (recommended: transfer files are transient and
   deleted on success), or accept them for one release with a warning?
2. **Keyed MAC:** accept the in-file SHA-256 digest? It catches a wrong passphrase, damage, truncation and blind
   tampering, and needs no new dependency. A true keyed MAC needs a tool that keeps the key off argv (`age`, or Python
   `hmac`), which machine setup would have to install before the copy runs; that could go in as an ideas row.
