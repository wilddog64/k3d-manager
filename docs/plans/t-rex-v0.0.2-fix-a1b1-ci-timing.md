# t-rex v0.0.2 fix — A1b-1 CI red: exit reports lost at shutdown, test client and readiness timing

**Status:** READY — rev 1, 2026-12-11 (Claude); intents approved; dispatch after a blind review (Neon unavailable: Fable)
**Intent approved:** operator, 2026-12-11
Intent approval words: "approved both" (to "Do you approve intents E1 and E2 for the t-rex CI fix (from my previous message)?").
**Bug:** [`docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md`](../bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md) (P2 proposed)
**Repo:** `wilddog64/t-rex`, branch `v0.0.2`, base `04dc0a2`
**Parent contract (inlined; the worker cannot read the parent):** A1b-1 M3: on SIGTERM the server hangs up every pane,
SIGKILLs any still alive 2 s later, sends one `pane_exited` per pane to the attached client, then `bye`, then exits 0
and removes its socket. A pushed `pane_exited` may arrive between any two reply frames (protocol: pushes are
unsolicited).

## Root cause (from code at `04dc0a2`)

1. **Product (M3 gap):** `Engine::orderly_shutdown` (`src/server/session.rs:226-240`) waits a fixed 2600 ms for
   `live_count() == 0`, then sends `bye`. `lifecycle_loop` (`:433-500`) SIGKILLs a HUP-ignoring pane 2 s after it
   handles `Shutdown` and reaps on a later 50 ms tick. Margin about 550 ms; past it, `bye` goes out first, and the late
   `queue_exit` (`:511`) lands after `bye` or is never written. CI macOS: `sigterm_hangs_up_panes_and_cleans_up`
   read EOF after two frames (`tests/pane.rs:132` via `:646-648`).
2. **Test client:** `Client::snapshot` (`tests/pane.rs:155-167`) asserts every frame is `screen`; a legitimate pushed
   `pane_exited` fails it. CI both OSes: `child_sees_only_fds_0_to_2` (`fdcheck.pl` exits 0.2 s after printing).
3. **Test readiness:** `stalled_client_does_not_stall_reaping` (`:345`) polls full snapshots of a 1000×1000 styled pane
   until `REAP_READY` (each poll is a full-screen JSON dump, slow in debug builds); 15 s timeout on Ubuntu CI.

## Before You Start

- Work in the t-rex worktree on branch `v0.0.2` at `04dc0a2`; read this spec, `src/server/session.rs` (`:150-300`,
  `:425-545`), `src/server/listen.rs:210-225`, `tests/pane.rs` in full and the fixtures it names before editing.

## Change

- `src/server/session.rs`:
  - `lifecycle_loop` reads the SIGKILL delay from `kill_after()` = env `T_REX_SERVE_KILL_AFTER_MS` (test knob, same
    pattern as `T_REX_SERVE_WRITE_TIMEOUT_MS` in `src/server/listen.rs:218`; default 2000, accepted range 100–10000,
    otherwise default).
  - When `lifecycle_loop` breaks (`shutting && children.is_empty()`) it signals completion: `Engine` gains
    `life_done: Arc<(Mutex<bool>, Condvar)>`, set to true and notified on exit.
  - `orderly_shutdown` replaces the fixed 2600 ms wait with a wait on `life_done`, bounded by `kill_after() + 1000 ms`.
    All other ordering is unchanged: pending exits, then `bye` with `close_after`, then the 500 ms completion wait.
- `tests/pane.rs`:
  - `Client` gains `pushed: VecDeque<Value>`. A new `read_reply()` reads frames, moves any `pane_exited` into `pushed`
    and returns the first other frame; `request`, `snapshot` (and so `all_text`, `wait_text`, `list`, `new_pane`) use
    it. A new `next_exit()` returns from `pushed` first, else reads. Tests that read `pane_exited` directly (`:301`,
    `:629`, `:646-652`) use `next_exit()`; `bye` is read with `read()` after the exits.
  - `stalled_client_does_not_stall_reaping`: wait for a marker file instead of `wait_text(full, "REAP_READY")`.
- `tests/fixtures/reap-screen.pl`: after printing, create the file named by env `READY_FILE` (if set), then idle.

## Files

- `src/server/session.rs`
- `tests/pane.rs`
- `tests/fixtures/reap-screen.pl`
- `tests/fixtures/*`

## New tests (`tests/pane.rs`)

1. `snapshot_tolerates_pushed_pane_exited` — a pane that prints `DONE` and exits at once; sleep 300 ms; `all_text`
   contains `DONE`, then `next_exit()` returns that pane's `pane_exited`. Red on pre-fix test client (snapshot asserts
   `screen`).
2. `sigterm_reports_late_killed_pane_before_bye` — server with `T_REX_SERVE_KILL_AFTER_MS=3000`; one HUP-ignoring pane
   (`ignore-hup.sh`); SIGTERM; the next frames are that pane's `pane_exited` with `signal` 9, then `bye`; exit 0 within
   6 s; socket removed. Red on pre-fix `orderly_shutdown` (fixed 2600 ms deadline sends `bye` first). Control: same
   test with the default kill-after passes on both.
3. `kill_after_knob_bounds` — `T_REX_SERVE_KILL_AFTER_MS=5` and `=abc` behave as the default 2000 ms (pane alive at
   1.5 s after SIGTERM, gone by 3 s).

Changed existing tests: `child_sees_only_fds_0_to_2`, `stalled_client_does_not_stall_reaping`,
`sigterm_hangs_up_panes_and_cleans_up` and the readers at `:301` and `:629` (to `next_exit()`).

## Rules

- Gates (paste output): `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings`; `cargo test --locked`;
  `cargo deny check`; `cargo test --locked --test pane` 10 times in a row, all green; and all of it again with
  `TMPDIR` set to a 70-character directory.
- No new crate, no `unsafe`, no change to any other server timing or frame order. LF line endings.

## Definition of Done

- [ ] All gates pass; output pasted.
- [ ] Each mutant below applied, its test red, restored green (pasted).
- [ ] Last message lists every file changed; changes left uncommitted.

## What NOT to do

- Do not update `memory-bank/`, commit, push, open a PR or skip hooks.
- Do not change files outside `## Files`; do not raise test timeouts to make a test pass.
- Do not change the 2 s default SIGKILL delay or remove the 500 ms completion wait.
- The `life_done` wait must stay bounded (`kill_after() + 1000 ms`). No test can force a SIGKILLed child to stay
  unreaped, so the bound is checked in review, not by a mutant.

## Contract readers

- New env `T_REX_SERVE_KILL_AFTER_MS`: reader `src/server/session.rs` (new), writer `tests/pane.rs` (new test 2,
  3). Neighbouring knobs (grep 2026-12-11): `T_REX_SERVE_WRITE_TIMEOUT_MS` `src/server/listen.rs:218`, `tests/pane.rs:400`;
  `T_REX_SERVE_IDLE_SECS` `src/server/daemon.rs:24`, `tests/pane.rs:591`. No docs mention these knobs.
- `orderly_shutdown` caller: `src/server/daemon.rs:107` (unchanged).

## Acceptance

```yaml
must:
  - id: M1
    text: On SIGTERM the attached client receives one pane_exited for every pane, including one SIGKILLed late, before bye, and the server exits 0 with its socket removed.
  - id: M2
    text: The test client accepts a pushed pane_exited between reply frames and hands it to the test that expects it.
  - id: M3
    text: The pane suite passes 10 runs in a row locally and in CI on ubuntu-latest and macos-latest.
must_not:
  - id: N1
    text: bye is sent while a pane is still unreported.   # mutant: restore the fixed 2600 ms deadline → test 2 red
  - id: N3
    text: The client drops or misorders a pushed pane_exited.   # mutant: read_reply discards pane_exited instead of buffering → test 1 red
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N3]
    intent: "On my Mac, Claude shows the new shutdown test fails on today's server and passes on the fix, and that each sabotaged copy (old fixed wait, a client that loses exit messages) is caught."
  - id: E2
    kind: live
    proves: [M3]
    intent: "On GitHub, t-rex CI on the pushed fix is green on both Ubuntu and macOS, which unblocks marking A1b-1 verified."
interface:
  - env T_REX_SERVE_KILL_AFTER_MS (test knob, 100-10000, default 2000)
```
