# Verdict — NOT READY

Reviewed `adversary-checks` PR #5, `main...de9aedd`, against all three referenced specifications. The review found **six blocking issues and three should-fix issues**. The existing tests pass, but additional offline checks reproduced failures.

## BLOCKING

| # | File and line | Finding and concrete failing input |
|---|---|---|
| B1 | `adversary_checks/cli.py:102–109` | **Host gate accepts malformed identities.** An allowlisted hostname followed by `0xff` and a newline, with the matching UUID, passes because decoding discards the invalid byte. Reproduced exit 1 with 14 commands executed. M1 requires exit 3 and only two identity commands. |
| B2 | `adversary_checks/checks/host_posture.py:155–157,199` | **Sensitive filenames enter results.** A recognized private key whose basename is a synthetic hardware UUID retains that UUID in the result detail. `_safe_name` only replaces control characters and truncates. Reproduced. Violates N1. |
| B3 | `host_posture.py:229–241` | **Malformed listener output can pass.** A captured header followed by `tcp4 0 0 *.9999 *.* LISTEN extra` produces `pass`, because the parser silently skips the row. Reproduced. The exposed listener should fail or the malformed output should produce `unknown`. |
| B4 | `host_posture.py:275–276` | **Auto-login can falsely pass.** Return code 1, empty stdout and stderr `other file does not exist` produces `pass`. Reproduced. The diagnostic does not establish that the auto-login preference is absent. |
| B5 | `host_posture.py:259,262–268` | **Unrecognized replies can pass or crash parsing.** A leading space before `FileVault is On.` produces `pass`. A single `0xff` raises `UnicodeDecodeError`. Both reproduced. The CLI converts the exception into a whole-run error and discards item results. The affected item should be `unknown`. |
| B6 | `host_posture.py:180–187` | **Truncated OpenSSH keys can pass.** A recognized OpenSSH header followed by only 44 base64 characters encoding the magic and `aes256-ctr` produces `pass`. Reproduced. The specification requires 64 characters decoding to 48 bytes. |

## SHOULD

| # | File and line | Finding and concrete failing input |
|---|---|---|
| S1 | `host_posture.py:44–54` | **Descriptor leak.** Injecting `OSError(EIO)` into `fstat` after opening a regular file leaves its descriptor open. Reproduced. The exception handler closes the already-closed parent descriptor instead of the leaf. |
| S2 | `adversary_checks/scope.py:35–48,88–109` | **Scope loaders remain coupled.** A valid `[[host]]` configuration without `[[target]]` fails loading. Conversely, a valid target with a malformed host prevents `secret-exposure` from running. This conflicts with the parent specification’s independent-reader requirement. |
| S3 | `adversary_checks/cli.py:71–84` | **Result directory symlinks are followed.** If the result directory is a symlink to another existing directory, `chmod` changes that directory’s permissions and subsequent writes follow it. Identified by inspection only, without accessing the real results directory. |

## NIT

- `README.md:3–7` describes pass/fail but omits refusal, unknown/error outcomes and the corresponding exit codes. It also omits the current limitation that stealth mode cannot report pass.
- `CHARTER.md:21–27` correctly includes the approved scope widening. I found no additional charter discrepancy.

## Offline verification

The review brief has no `## Rules` section. Its explicit read-only restrictions preclude implementation changes and the general repository gates. I ran the permitted unit suites in a temporary copy of the pinned commit.

**86 tests passed, zero failures, zero skips in the executed suites.** Nine pre-commit tests were excluded because they invoke prohibited Git operations.

Actual final suite output:

```text
test_host_posture
.........................................
----------------------------------------------------------------------
Ran 41 tests in 22.155s

OK

test_cli
.........
----------------------------------------------------------------------
Ran 9 tests in 0.017s

OK

test_scope
..........
----------------------------------------------------------------------
Ran 10 tests in 0.008s

OK

test_entry_point
...
----------------------------------------------------------------------
Ran 3 tests in 0.097s

OK

test_install_gitleaks
........
----------------------------------------------------------------------
Ran 8 tests in 0.460s

OK

test_secret_exposure
...............
----------------------------------------------------------------------
Ran 15 tests in 2.074s

OK
```

Two initial test setup failures were corrected. Direct module selection under isolated Python could not import `tests`, and the initial scratch archive omitted `README.md`. Discovery and the restored README resolved them.

Additional offline reproduction output:

```text
malformed name exit 1 commands 14
listen-ports pass
auto-login pass
filevault pass
ssh-key-passphrase pass
synthetic UUID retained True
filevault invalid byte UnicodeDecodeError
leaf fd still open True
```

Both repository status checks returned empty output, with the private results directory excluded. The scratch copy was removed. No live host check, network command, sudo, staging, commit or push was performed.

**Changed files — none.**