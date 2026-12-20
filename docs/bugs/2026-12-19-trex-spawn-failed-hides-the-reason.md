# t-rex: "spawn failed" hides why a pane could not start; seen once on GitHub's Mac, cause unknown

**Status:** OPEN — found 2026-12-19 (Claude, t-rex CI); fix spec rev 1 for the missing reason, cause still unknown
**Priority:** P2 (proposed; a pane can fail to start with no trace of the reason, and 2b-1a's three green CI runs wait for it)
**Severity:** Medium
**Introduced by:** pre-existing (v0.0.2 child A1b-1, `b7af761`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-19
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Intent approval words:**
**Intent approved:**
**Prior art:** `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md:116` (the client gets only `spawn failed`, on purpose); `docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md` (other tests)

## Facts

- t-rex CI run 50565534273 attempt 2 (`c05014f`), macOS: `creation_is_counted_from_the_request_and_returns_to_zero` failed, `spawn` returned `spawn failed`. Attempt 1 of the same commit passed.
- `src/server/session.rs`, `spawn_loop`: `Err(_) => reply "spawn failed"`. The error of `pty::open` is dropped; nothing is logged.
- Not reproduced: 240 runs of the test (4 at a time) and 25 runs of all unit tests on m4; 109 runs of all unit tests on one GitHub Mac (run 50566374448, temporary branch, deleted).
- Ruled out on m4: the limit on open files (passes with 100).
- Guess, not tested: the failing run was the first one on a fresh machine, the 109 runs shared one machine.

## Fix

1. `spawn_loop`: before the reply, one line on the server's standard error: `t-rex serve: pane <id> could not start: <error>`. The error text only: no environment, no arguments.
2. The client still gets `spawn failed`, unchanged.
3. Test: a pane whose start fails for a known reason gives that reason in the log and `spawn failed` to the client. An environment value given with the request does not appear in the log.

The cause is fixed in a second step, once the log has shown it.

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
