# t-rex: a shutdown test can hang forever; it stopped a GitHub run for 81 minutes

**Status:** LANDED — t-rex `d30ec4a2` (Luna; verified by Claude 2026-12-19: both tests pass with the 60 ms pause, old code hangs and fails; full suite and 40 repeats green; breaks a28b and a32 red). Open: three green CI runs in a row
**Priority:** P2 (proposed; test only, but one hang blocks CI until GitHub's 6 hour limit, and 2b-1a's three green CI runs wait for it)
**Severity:** Low
**Introduced by:** `c05014f` or an earlier commit of child 2b-1a (t-rex `v0.0.2`)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Waiting on:** scheduled run — since 2026-12-19
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Intent approval words:** "yes" (operator, 2026-12-19, to "Do you approve Luna making this t-rex fix, so that the shutdown tests always finish, still catch a wrong time limit, and a GitHub run stops after 20 minutes at most?"; HT-E1)
**Intent approved:** operator, 2026-12-19
**Prior art:** `docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md` (other tests; timing); find-similar-docs had no credential on m4, list of slugs read instead

## Facts

- t-rex CI run 50571055197 attempt 2 (`c5772262`), Linux: `the_drain_counts_from_the_given_start` ran from 02:38 to 04:00 UTC, until Claude cancelled the run. Attempt 1 of the same commit passed in under 3 minutes.
- Cause, in the test and not in the server: the test gives `handle` an empty function as `wake_reader`. The real server passes one that closes the reading side of the connection. With the empty one, the reader stays blocked unless the shutdown itself calls `closer`.
- The shutdown calls `closer` only when the attachment is still registered. If the writer sends `bye` and takes the attachment away first, nobody ends the reader, and the test's `join` waits forever.
- Proof, m4, 2026-12-19: a pause of 60 ms before the shutdown reads the attachment makes the old test hang every time (stopped after 15 s). In the same place `a_command_after_the_deadline_gets_no_answer`, with the same empty function, fails after 2 s.
- The real server is not affected: `src/server/listen.rs` passes the real function.

## Fix

1. `src/server/listen.rs`, `test_link`: return a fifth value, a function that shuts down the reading side of the server's end, like the real `wake_reader` in the same file.
2. `src/server/session.rs`, `a_command_after_the_deadline_gets_no_answer`: pass that function as `wake_reader`. Set the client's read timeout **before** the shutdown: macOS refuses it once the other side is closed.
3. `src/server/session.rs`, `the_drain_counts_from_the_given_start`: no socket and no thread any more. Register, with `attach_output`, a `test_attachment` whose completion never completes and whose `closer` sets a flag. Call `orderly_shutdown_from` with a start such that 200 ms are left. Check: it took at least 200 ms, less than 5 s, and the flag is set. (Passing the real function here is not enough: the shutdown then ends at once, and the test no longer sees a limit that is counted from the wrong moment.)
4. `.github/workflows/ci.yml`, job `gates`: `timeout-minutes: 20`.

Tried on a scratch copy: all tests green; 40 further runs of all unit tests green; both tests green with the 60 ms pause.

## Files

| File | Change |
|---|---|
| `src/server/listen.rs` | 1 (test code only) |
| `src/server/session.rs` | 2, 3 (test code only) |
| `.github/workflows/ci.yml` | 4 |

## Rules

1. Change only the files above, and no line outside `#[cfg(test)]` code in the two Rust files. LF line endings. No new dependency. Leave the changes uncommitted.
2. Run cargo as `env -u HOMEBREW_GITHUB_API_TOKEN -u BW_SESSION -u CLAUDE_CODE_MESSAGING_TOKEN nice -n 15 cargo ... -j 2 --offline`, one command at a time: `fmt --check`, `clippy --all-targets -- -D warnings`, `test`.

## What NOT to do

- Do not change how the server shuts down. Do not remove or weaken another check. Do not add a sleep that decides a result.
- No `--no-verify`, no pull request.

## Acceptance

```yaml
must:
  - id: M1
    text: The two tests end on every order of writer and shutdown, also with a 60 ms pause before the shutdown reads the attachment.
  - id: M2
    text: A CI job ends after 20 minutes at the latest.
must_not:
  - id: N1
    text: The changed test stays green when the limit is counted from the call instead of the given start, or when the connection is not closed at the limit.
    red_on_prefix: breaks a28b (limit from the call) and a32 (no closer), each red on the_drain_counts_from_the_given_start
evidence:
  - id: HT-E1
    proves: [M1, M2, N1]
    kind: offline
    how: "both tests with the pause on old code (hang, fail) and new code (pass), the breaks of child 2b-1a, full suite, 40 repeats, by Claude; then three green CI runs in a row"
    intent: "t-rex's shutdown tests always finish and still catch a wrong time limit, and a GitHub run can never hang for more than 20 minutes."
interface: []
```
