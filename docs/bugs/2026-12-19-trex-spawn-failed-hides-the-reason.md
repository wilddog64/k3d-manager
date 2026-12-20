# t-rex: "spawn failed" hides why a pane could not start; seen once on GitHub's Mac, cause unknown

**Status:** LANDED — t-rex `c5772262` (Luna; verified by Claude 2026-12-19: full suite green, new test red without the line and on breaks SF-a to SF-d). Open: the cause on GitHub's Mac, to be read from this log line when it happens again
**Priority:** P2 (proposed; a pane can fail to start with no trace of the reason, and 2b-1a's three green CI runs wait for it)
**Severity:** Medium
**Introduced by:** pre-existing (v0.0.2 child A1b-1, `b7af761`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-19
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Intent approval words:** "yes" (operator, 2026-12-19, to "Do you approve Luna making t-rex write the real reason to its log when a pane can't start, while the user still sees the short message and no private value reaches the log?"; SF-E1)
**Intent approved:** operator, 2026-12-19
**Prior art:** `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md:116` (the client gets only `spawn failed`, on purpose); `docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md` (other tests)

## Facts

- t-rex CI run 50565534273 attempt 2 (`c05014f`), macOS: `creation_is_counted_from_the_request_and_returns_to_zero` failed, `spawn` returned `spawn failed`. Attempt 1 of the same commit passed.
- `src/server/session.rs`, `spawn_loop`: `Err(_) => reply "spawn failed"`. The error of `pty::open` is dropped; nothing is logged.
- Not reproduced: 240 runs of the test (4 at a time) and 25 runs of all unit tests on m4; 109 runs of all unit tests on one GitHub Mac (run 50566374448, temporary branch, deleted).
- Ruled out on m4: the limit on open files (passes with 100).
- Guess, not tested: the failing run was the first one on a fresh machine, the 109 runs shared one machine.

## Fix

1. `src/server/session.rs`, `spawn_loop`, last arm of the `match` on `pty::open`: before the reply, write one line with the module's own standard-error function (the one that ignores a write error; never `eprintln!`, which ends the thread when standard error is closed): `t-rex serve: pane <id> could not start: <error>`. `<error>` is the error's `Display` text with control characters replaced by a space, at most 200 characters.
2. Nothing else goes into the line: no environment, shell path, folder or request. The client still gets `spawn failed`.
3. `docs/ui-protocol.md:42`: one sentence: the reason is in the server's standard error, not in the reply.

The cause of the failure on GitHub's Mac is fixed in a second step, once the log has shown it.

## Files

| File | Change |
|---|---|
| `src/server/session.rs` | 1, 2 |
| `docs/ui-protocol.md` | 3 |
| `tests/pane.rs` | the new test |

## New test (`tests/pane.rs`)

`a_pane_that_cannot_start_leaves_the_reason_in_the_log_only`: start a real server. Write an executable script (mode 0700) whose first line is `#!/no/such/interpreter` into the scratch folder. Send `new_pane` with `SHELL` set to it and `CANARY=private-value-7319` in the environment.

- The reply is the error `spawn failed`, and the whole reply contains neither `No such file` nor `private-value-7319`.
- The server's log gets, within 3 s (poll, no fixed wait), exactly one line that starts with `t-rex serve: pane ` and contains `could not start: ` followed by a reason that is not empty. The log contains neither `private-value-7319` nor the path of the script.
- Control: a pane with `cat.sh` then starts on the same server, and the log still has exactly one such line.

Breaks for the verifier, each red on this test: SF-a the line removed; SF-b the reason sent to the client; SF-c the request's environment added to the line; SF-d the fixed text without the reason.

## Rules

1. Change only the files above. LF line endings. No new dependency. Leave the changes uncommitted.
2. Run cargo as `env -u HOMEBREW_GITHUB_API_TOKEN -u BW_SESSION -u CLAUDE_CODE_MESSAGING_TOKEN nice -n 15 cargo ... -j 2 --offline`, one command at a time: `fmt --check`, `clippy --all-targets -- -D warnings`, `test`.

## What NOT to do

- Do not retry a failed start, and do not change the number of panes, the protocol or other error texts.
- Do not change other tests. Do not add a sleep that decides a result.
- No `--no-verify`, no pull request.

## Acceptance

```yaml
must:
  - id: M1
    text: When a pane cannot start, the server's log holds the reason.
must_not:
  - id: N1
    text: The client gets more than the short message, or the log holds a value from the environment.
    red_on_prefix: a break that logs the whole request, and one that sends the reason to the client
evidence:
  - id: SF-E1
    proves: [M1, N1]
    kind: offline
    how: "new test red on the old code, the two breaks red, full suite, by Claude; then three green CI runs in a row"
    intent: "When t-rex cannot start a pane, its log shows the real reason, the user still sees the short message, and no private value reaches the log."
interface:
  - "t-rex serve: one more line on standard error"
```
