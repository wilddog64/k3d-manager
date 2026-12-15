# Verdict — NOT READY

Completed the independent, read-only review against `adversary-checks@f8c41ec`. I found four blocking issues in the proposed fix.

## BLOCKING

| Finding | Reference | Concrete failing input |
|---|---|---|
| Dangling links can resolve to readable files | Change 2, `_follow_open` | `.zshrc → missing/../ok`, where `missing` does not exist and `ok` is a regular file. The proposed resolver reads `ok` despite the dangling link. |
| A directory rename defeats the stated containment guarantee | Change 2, `_walk_open` | Move the opened target directory outside the scratch home before opening its leaf. The retained directory descriptor reads the file outside home. |
| Git failure can change the outcome | Change 3, `cli.py:27–33` | Fake Git returns byte `0xff`. `text=True` raises `UnicodeDecodeError`, which escapes `_repo_commit` and changes the run to `error`. |
| Test 10 contradicts existing status precedence | Test 10, `host_posture.py:146–150` | One regular unencrypted key and one symlink, with the default empty unattended list, produce `fail`, while the test requires `error`. Listing the regular key as unattended produces the intended `error`. |

All four were reproduced using isolated scratch fixtures.

## SHOULD

| Finding | Reference | Concrete failing input |
|---|---|---|
| A disappearing link is silently skipped | Change 2, `_follow_open`; `host_posture.py:88` | Remove `.zshrc` between the initial `ELOOP` and the subsequent `lstat`. `FileNotFoundError` escapes and is treated as a missing file. |
| The proposed helper leaks a descriptor on metadata failure | Change 2, `_walk_open` | Make `os.fstat(nxt)` raise `OSError(EIO)` after opening the leaf. The leaf descriptor remains open. |
| Repository attribution can be incorrect | Change 3, `_repo_commit` | Extract a tarball without `.git` beneath another Git checkout. Git can return the enclosing repository's HEAD. Account for linked worktrees as well. |
| Scrubbing the environment does not isolate repository configuration | Change 3, closed command list | A checkout with a local `include.path` configuration can cause Git to consult an additional configuration file. The spec should define the intended trust boundary. |
| Test 12's baseline explanation is incorrect | Test 12, `tests/test_host_posture.py:81–82` | The default firewall-off fixture already causes exit 1. The old implementation also exits 1. The `plaintext-secrets` assertion is what distinguishes the fix. |
| Test 16 lacks recorded command identity | Fixture changes, `tests/test_host_posture.py:125–137` | Recording only `cwd` and environment cannot independently identify the Git subprocess. Record the command alongside both values. |
| One mutant is underspecified | Acceptance N2, `host_posture.py:69–71,117` | Passing `home_real` to the unchanged `_read_key_limited` raises `TypeError`. Define a behavioral mutant that actually enables following an SSH entry. |

## NIT

- **Contract readers** — `tests/test_host_posture.py:460–464` calls `host_posture.run()` directly. It never exercises the proposed CLI Git invocation.
- **Fixture attribution** — `tests/test_host_posture.py:104` identifies every generated fake as captured on m2-air on December 11. The new Git capture is from m4 on December 12.

## Remaining review results

The proposed listener classifier correctly handles the reviewed wildcard, loopback, mapped IPv6, link-local and truncated-address examples. Tests 1–5 and their named mutants appear consistent.

Tests 6–9, 11 and 13–15 are feasible with isolated fixtures. Tests 10, 12 and 16 need the corrections above. The three-file implementation scope otherwise appears reasonable for one worker run.

The spec should also explicitly resolve the treatment of hard-linked targets, case-insensitive home aliases and a symlinked home directory before dispatch.

## Offline gate output

Existing host-posture suite, Python 3.13.6, isolated extract of `f8c41ec`:

```text
.....................
----------------------------------------------------------------------
Ran 21 tests in 9.746s

OK
```

**21 passed, 0 failures, 0 skips.**

Additional scratch probes produced:

```text
ok exists True read b'fixture'
missing 62
missing/../ok exists False read b'fixture'
ok/ exists False read b'fixture'
ok/../ok exists False read b'fixture'
vanished before lstat FileNotFoundError
invalid bytes UnicodeDecodeError
directory moved after open: b'outside fixture'
```

```text
test 10 default HostItem(id='ssh-key-passphrase', severity='high', status='fail', detail=[{'file': 'regular', 'encrypted': False}])
test 10 listed HostItem(id='ssh-key-passphrase', severity='high', status='error', detail=[{'file': 'regular', 'encrypted': False}])
test 12 baseline exit 1
```

Both repository status checks returned empty output.

The dispatched review brief has no Rules section and expressly prohibits edits. The linked draft's 91-test implementation gate and mutation gates were therefore not run. The full existing suite also contains tests that execute prohibited Git staging and commit commands. I did not run the repository-wide Make or audit gates under this read-only review.

No network commands, live host-posture checks, real credential reads, or Git staging, commit or push operations were performed.

## Files changed

**None.** Both repositories remain unchanged.