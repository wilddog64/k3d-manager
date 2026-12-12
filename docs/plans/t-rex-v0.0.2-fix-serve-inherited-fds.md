# t-rex v0.0.2 fix — `serve` drops inherited descriptors before anything else; SIGTERM test dumps evidence

**Status:** READY — rev 1, 2026-12-11 (Claude); intents approved; dispatch after the Fable blind review is folded
**Approval:** operator 2026-12-11, "yes for both" (to "Should I write the t-rex fix spec for the fd leak plus the
permanent failure dump?")
**Intent approval words:** "approved those two" (E1, E2), 2026-12-11
**Intent approved:** operator, 2026-12-11
**Bugs:** [`docs/bugs/2026-12-11-trex-serve-leaks-inherited-fds-into-panes.md`](../bugs/2026-12-11-trex-serve-leaks-inherited-fds-into-panes.md) (P2, security track);
[`docs/bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md`](../bugs/2026-12-11-trex-a1b1-ci-red-pane-tests-timing.md) (SIGTERM recurrence, unexplained)
**Repo:** `wilddog64/t-rex`, branch `v0.0.2`, base `d3e3ea5`
**Track:** security standing track (fd leak); no release slot needed.
**Parent contract (inlined):** A1b-1 rule "children start clean": a pane's shell sees only descriptors 0, 1, 2; its
environment is cleared to a safe list (`src/server/pty.rs`, `env_clear`). The crate is `#![forbid(unsafe_code)]`.

## Problem

Any descriptor that the process starting `t-rex serve` holds open without close-on-exec reaches every pane shell.
Reproduced on m4 (2026-12-11, `d3e3ea5`): `bash -c 'exec 7</dev/null; cargo test --locked --test pane -- --exact
child_sees_only_fds_0_to_2'` fails at `tests/pane.rs:560`; without `exec 7` it passes. GitHub runners hold such
descriptors, so the test fails on CI on both OSes.

## Why not close them in the child

The only hook in the pinned stack is `pty_process::blocking::Command::pre_exec` (`unsafe`, `blocking/command.rs:209`);
`nix 0.32` `close` needs `IntoRawFd` and `fcntl` needs `AsFd` (`unistd.rs:1363`, `fcntl.rs:862`), and building either
from a bare number is `unsafe` in std. `#![forbid(unsafe_code)]` stays.

## Change

- `src/server/daemon.rs`, first statement of `serve()` (before signal registration):
  - `inherited_fds() -> Vec<i32>`: list `/dev/fd` (macOS and Linux), drop the iterator, then keep each number ≥ 3 for
    which `std::fs::metadata("/dev/fd/<n>")` still succeeds (this excludes the listing's own, now closed, handle).
  - If the list is empty: continue as today.
  - If not empty and env `T_REX_SERVE_FDS_CLEAN` is not `1`: replace the process (same pid) with
    `/bin/sh -c 'exec "$0" serve <n1>>&- <n2>>&- …' <current_exe>` via `std::os::unix::process::CommandExt::exec`,
    with `T_REX_SERVE_FDS_CLEAN=1` set on that `Command` (safe `Command::env`; no `env::set_var`). Numbers come only
    from `inherited_fds()` (integers), never from input. `exec` returns only on failure: report
    `t-rex serve: cannot drop inherited descriptors` and return 1.
  - If not empty and `T_REX_SERVE_FDS_CLEAN=1`: report `t-rex serve: inherited descriptors remain open` and return 1
    (fail closed, no loop).
  - Panes keep `env_clear()`, so the marker never reaches a pane (assert in the new test).
- `tests/pane.rs`:
  - `Server::start_with_inherited_fd(...)`: same as `start`, but launches `/bin/sh -c 'exec 7</dev/null; exec "$0"
    serve' <t-rex bin>` so the server inherits descriptor 7 (no change to the test process's own descriptors).
  - `sigterm_hangs_up_panes_and_cleans_up`: after `wait_exit`, read every frame until EOF; on failure the assertion
    message holds all frames, `p1`/`p2`, and `s.log_text()` (the diagnostic dump from the 2026-12-11 investigation,
    without any server trace lines). Assertions unchanged in meaning: two `pane_exited` then `bye`.

## Files

- `src/server/daemon.rs`
- `tests/pane.rs`

## New tests (`tests/pane.rs`)

1. `inherited_fd_never_reaches_pane` — `start_with_inherited_fd`; a pane running `fdcheck.pl` prints `FD_OK`; and
   `envcheck`-style check that `T_REX_SERVE_FDS_CLEAN` is absent from the pane env (new fixture line or a shell `env`
   pane). Red on `d3e3ea5` (reproduced).
2. `inherited_fd_server_keeps_pid_and_serves` — `start_with_inherited_fd`; the pid the harness holds is the server's
   (`getsid` equals it, as `server_runs_in_own_session`); `list` answers; SIGTERM exits 0 and removes the socket.
3. `clean_marker_with_open_fd_fails_closed` — launch with descriptor 7 open **and** `T_REX_SERVE_FDS_CLEAN=1`: exits 1
   within 2 s with `inherited descriptors remain open` on stderr, no socket created. Red against mutant N2.

Existing tests stay green unchanged except `sigterm_hangs_up_panes_and_cleans_up` (dump on failure only).

## Rules

- Gates (paste): `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings`; `cargo test --locked`; `cargo deny
  check`; `cargo test --locked --test pane` 10 times, all green; all of it again with `TMPDIR` at a 98-character
  directory **and** inside `bash -c 'exec 7</dev/null; exec 8>/dev/null; …'` (the CI condition).
- No `unsafe`, no new crate, no change to pane spawning. LF line endings.

## Definition of Done

- [ ] Gates pasted; each mutant applied, its test red, restored green (pasted).
- [ ] Last message lists every file changed; changes uncommitted.

## What NOT to do

- Do not update `memory-bank/`, commit, push, open a PR or skip hooks.
- Do not relax `#![forbid(unsafe_code)]`, add a crate, or use `pre_exec`.
- Do not build the `sh -c` string from anything but the integer list and `"$0"`.

## Contract readers

- New env `T_REX_SERVE_FDS_CLEAN`: writer and reader `src/server/daemon.rs`; tests 1, 3. Pane env is cleared
  (`src/server/pty.rs` `env_clear`), so no pane reads it.
- Start-up order: `src/main.rs:33` dispatches `serve` before config load (unchanged); the re-exec happens before
  `flag::register` (`src/server/daemon.rs:34-43`), `ensure_dir`, `listen` and `setsid`.
- Callers that track the server pid (tests' `Server`, future `t-rex attach` auto-start): `exec` keeps the pid.

## Acceptance

```yaml
must:
  - id: M1
    text: A pane's shell sees only descriptors 0-2 even when the process that started t-rex serve had other descriptors open.
  - id: M2
    text: The server keeps its pid through the clean-up and serves normally; with no inherited descriptors it starts exactly as before.
  - id: M3
    text: If the SIGTERM test fails, its message shows every frame received and the server log.
must_not:
  - id: N1
    text: An inherited descriptor reaches a pane.   # mutant: return early from the inherited-fd check → test 1 red (as d3e3ea5)
  - id: N2
    text: The server loops re-executing itself or keeps running with inherited descriptors after the marker is set.   # mutant: ignore T_REX_SERVE_FDS_CLEAN → test 3 hangs past 2 s / red
  - id: N3
    text: The clean-up marker reaches a pane's environment.   # mutant: drop env_clear for the marker (add it to the safe list) → test 1 red
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    intent: "On my Mac, Claude shows a pane no longer sees a descriptor the launcher left open (it did before the fix), that the server keeps running normally, and that each sabotaged copy is caught."
  - id: E2
    kind: live
    proves: [M1]
    intent: "On GitHub, t-rex CI on the pushed fix is green on Ubuntu and macOS, three runs in a row, which also tells us whether the SIGTERM failure recurs."
interface:
  - env T_REX_SERVE_FDS_CLEAN (internal re-exec marker)
```
