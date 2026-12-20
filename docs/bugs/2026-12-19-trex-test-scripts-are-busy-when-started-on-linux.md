# t-rex: on Linux a test sometimes can't start the script it has just written

**Status:** LANDED — t-rex@698093f on `v0.0.2`, 2026-12-20 (Luna; Claude: Linux container 20 of 20 red before, 0 of 20 after, full suite on m4); three green GitHub runs in a row on that commit (run 50629073133, attempts 1 to 3)
**Priority:** P2 (proposed; test only, but it turns a GitHub run red by chance, and 2b-1c's three green runs wait for it)
**Severity:** Low
**Introduced by:** pre-existing (t-rex `b92ed09`, v0.0.1)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "approved" (2026-12-20, to "Do you approve the t-rex one (TB-E1), so Luna can change how its tests write their small scripts?", the intent shown in full above it)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Prior art:** none (no document names "Text file busy"; list of slugs read, find-similar-docs has no credential on m4). Related, other cause: `docs/bugs/2026-12-19-trex-spawn-failed-hides-the-reason.md`

## Facts

- t-rex CI run 50593339282 attempt 3 (`54d7015e`), Linux: `source_exit_and_signal` got `Err(Spawn)` instead of `Err(ExitStatus(None))`. Attempts 1 and 2 of the same commit passed.
- Cause, in the tests: a test writes a script and starts it at once. While the file is open for writing, a test in another thread can start a program; that child holds a copy of the open file until its own `exec`. Linux refuses to run a file that anyone has open for writing ("Text file busy", error 26).
- Proof, 2026-12-19, `docs/assets/2026-12-19-trex-text-file-busy-probe.rs.txt` in `rust:1-slim` (Linux, arm64) on m4, 4000 starts each:

| Script written by | one at a time | four at a time |
|---|---|---|
| the test process (today) | 0 refused | 89 refused, error 26 |
| a separate process | 0 refused | 0 refused |

- The same program directly on macOS: 0 refused in all four cases. So this is not the cause of `spawn failed` on GitHub's Mac.
- t-rex itself is not affected: it never writes the programs it starts.

## Fix

1. New `tests/common/mod.rs` with one function `write_program(path: &Path, text: &str)`: starts `/bin/sh -c 'cat > "$1" && chmod 700 "$1"' write-program <path>` with the text on standard input, closes the input, waits, and asserts success. The test process never opens the file for writing. A comment says why.
2. Use it wherever a test writes a file that is then started: `stub` in `tests/source.rs`; `setup` and `write_source` in `tests/once.rs`; `fixture` in `tests/pane.rs` (read the fixture, then `write_program`), and the two scripts written directly in `tests/pane.rs` (`a_pane_that_cannot_start_leaves_the_reason_in_the_log_only`, `a_short_lived_program_leaves_its_last_screen_before_the_exit`). Files that are only read (configuration) stay as they are.
3. No retry, no pause, no lock, and no change under `src/`.

## Files

| File | Change |
|---|---|
| `tests/common/mod.rs` | new, 1 |
| `tests/source.rs` | 2 and the new test |
| `tests/once.rs` | 2 |
| `tests/pane.rs` | 2 |

## New test (`tests/source.rs`)

`a_program_just_written_always_starts`: four threads, 150 rounds each; each round writes its own script (`exit 3`) with `stub` and starts it with `run`; every result is `Err(ExitStatus(Some(3)))`. On Linux it is red when `stub` writes the file itself (2 in 100 starts are refused).

## Rules

1. Change only the files above. LF line endings. No new dependency. Leave the changes uncommitted.
2. Run cargo as `env -u HOMEBREW_GITHUB_API_TOKEN -u BW_SESSION -u CLAUDE_CODE_MESSAGING_TOKEN nice -n 15 cargo ... -j 2 --offline`, one command at a time: `fmt --check`, `clippy --all-targets -- -D warnings`, `test`. Your sandbox has no sockets: for `tests/pane.rs` use `--no-run`.

## What NOT to do

- Do not remove or weaken a test or check. Do not run tests one at a time to hide the problem.
- No `--no-verify`, no pull request, no change to `memory-bank/`.

## Contract readers

None: test helpers only. `tests/static_scan.rs` scans `src/`, not `tests/`.

## Acceptance

```yaml
must:
  - id: M1
    text: A test can start a script right after writing it, also while other tests start programs.
must_not:
  - id: N1
    text: A start is refused with "Text file busy" on Linux.
    red_on_prefix: a_program_just_written_always_starts with stub writing the file itself, in a Linux container
evidence:
  - id: TB-E1
    proves: [M1, N1]
    kind: offline
    how: "the new test in a Linux container, red with the old stub and green 20 times with the new one; full suite on m4, by Claude; then three green CI runs in a row"
    intent: "t-rex's GitHub checks no longer fail by chance because Linux refuses to start a test script that was written a moment before."
interface: []
```
