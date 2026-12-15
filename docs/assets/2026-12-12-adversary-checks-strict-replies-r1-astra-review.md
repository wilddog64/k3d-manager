# Verdict — NOT READY

Reviewed the proposed diff against `adversary-checks@de9aedd` in a temporary copy. All nine proposed regression tests caught their original defects, and all eleven mutants were detected. Three blocking issues remain.

## BLOCKING

| ID | Location | Finding and concrete failing input |
|---|---|---|
| B1 | Patched `host_posture.py:241–253` | Malformed listeners still produce `pass`. Reproduced with `tcp4 bad 0 127.0.0.1.22 garbage LISTEN` and `tcp4 0 0 *.9999 *.* LISTEN` followed by byte `0xff`. Violates N3. |
| B2 | Patched `host_posture.py:250` | A listener with a port consisting of 5,000 decimal digits raises `ValueError`. Reproduced CLI exit 2 with `items: []`. Violates M2. |
| B3 | Strict-replies spec lines 57, 160 | The optional timestamp pattern accepts arbitrary bytes. With rc 1, empty stdout, and stderr consisting of `0xff`, newline, then the exact missing-key diagnostic, auto-login incorrectly reports `pass`. Reproduced. Violates M2 and N3. |

## SHOULD

| ID | Location | Finding and concrete failing input |
|---|---|---|
| S1 | Strict-replies spec lines 25–27, parent lines 64–65 and 208 | The S2 justification explains fail-closed behavior but leaves the independent-reader requirement unresolved. A valid `acme/project` target followed by `[[host]]` containing only `name="m2-air"` raises `malformed host entry`. A valid host-only configuration raises `target must be an array of tables`. Both reproduced. |
| S2 | `tests/test_host_posture.py:168`, proposed test 2 | The existing CLI fixture supplies `pw_dir` without `pw_name`. Adding a synthetic recognized key named `id_ed25519` produces exit 2 and empty items. The spec forbids changing this fixture beyond test 11, so test 2 needs an explicit compatible fixture strategy. |
| S3 | Strict-replies spec lines 235–237, 269 | Mutant g requires each tool's exact passing reply, but stealth mode has no passing reply. Use its captured `off` response with altered rc and stderr. |

## NIT

Test 2 should use distinct prefixes or separate fixtures for uppercase and lowercase UUID filenames. On this Mac, names differing only in case collided during verification.

## Captured macOS compatibility

No newly unknown results were observed in the captured data.

- 24 setting replies classified as 17 passes and 7 failures.
- All 15 captured listener rows classified successfully.
- All three captured auto-login diagnostics passed.

## Gate output

The review brief is read-only. Nine pre-commit tests invoke explicitly prohibited Git operations, so I excluded them. The general k3d-manager implementation gates were outside this review's permitted scope.

**Proposed diff against existing permitted tests**

```text
FAIL: test_each_item_pass_fail_unknown_forms
(tool='defaults', args='read /Library/Preferences/com.apple.loginwindow autoLoginUser', expected='pass')

AssertionError: 'unknown' != 'pass'
- unknown
+ pass

----------------------------------------------------------------------
Ran 86 tests in 28.989s

FAILED (failures=1)
```

This matches the anticipated fixture failure.

**After the proposed fixture correction and ten scratch regression tests**

```text
................................................................................................
----------------------------------------------------------------------
Ran 96 tests in 29.101s

OK
```

96 passed, zero failures, zero skips. Nine hook tests excluded.

**Pre-fix and patched regression results**

```text
base test_01_gate:FAIL test_02_redact:FAIL test_03_listen:FAIL test_04_login:FAIL test_05_exact:FAIL test_06_key:FAIL test_07_fd:FAIL test_08_host:FAIL test_09_secret:FAIL test_10_update:ok
patch test_01_gate:ok test_02_redact:ok test_03_listen:ok test_04_login:ok test_05_exact:ok test_06_key:ok test_07_fd:ok test_08_host:ok test_09_secret:ok test_10_update:ok
```

**Mutants**

```text
a test_01_gate:FAIL
b test_02_redact:FAIL
c test_02_redact:FAIL
d test_03_listen:FAIL
e test_04_login:FAIL
f test_05_exact:FAIL
g test_05_exact:FAIL
h test_06_key:FAIL
i test_07_fd:FAIL
j test_08_host:FAIL test_09_secret:FAIL
k test_10_update:FAIL
mutants restored
```

**Additional offline reproductions**

```text
listen pass
listen pass
ValueError
login pass
long port CLI exit 2 items []
malformed host entry
target must be an array of tables
```

Both repository status checks returned empty output. The temporary copy was removed. No live host check, network command, sudo, staging, commit or push was performed.

**Changed files — none.**