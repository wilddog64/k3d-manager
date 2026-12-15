# t-rex v0.0.2 fix — `serve` closes inherited descriptors before anything else; SIGTERM test dumps evidence

**Status:** LIVE-VERIFIED 2026-12-12 — t-rex@96417514; offline mark recorded; CI green x3 Ubuntu + macOS at t-rex@96417514 (`docs/assets/2026-12-11-trex-ci-green-x3.txt`); rev 3, 2026-12-11 (Claude, during verification of the dispatched run: the `metadata` filter is racy on macOS; see Rev 3); dispatched as `trex-v002-fix-serve-inherited-fds`, correction sent
**Approval:** operator 2026-12-11, "yes for both" (to "Should I write the t-rex fix spec for the fd leak plus the
permanent failure dump?")
**Intent approval words:** "approved those two" (E1, E2), 2026-12-11; rev 2 re-confirmed "approved E1, and E2", 2026-12-11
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

## Design (rev 2)

The server closes them itself, first thing in `serve()`, while it is single-threaded and before it opens anything
(signal-hook's pipe comes from `flag::register`, `src/server/daemon.rs:34-43`). `nix::unistd::close` takes
`IntoRawFd`, which std implements for `RawFd` (`i32`), so `nix::unistd::close(7)` is safe code
(`nix-0.32.0/src/unistd.rs:1363`); `#![forbid(unsafe_code)]` stays.

Rev 1 re-executed through `/bin/sh -c 'exec "$0" serve N>&-'`; Fable's review showed, and Claude reproduced, that this
fails: macOS `/bin/sh` (bash 3.2.57) saves the closed descriptor at fd 10 and leaks it into the program
(`/bin/sh -c 'exec 7</dev/null; exec "$0" lsfd.pl 7>&-' /usr/bin/perl` printed `open: 0 1 2 3 10`, m4 2026-12-11; 3
is perl's own handle); dash parses `12>&-` as argument `12` plus `>&-`; and `tests/static_scan.rs` forbids `Command` and
`"-c"` in `server/daemon.rs` (`:10`, `:72`).

Prototype checked by Claude on m4, 2026-12-11 (scratch worktree of `d3e3ea5`, 17 added lines in `daemon.rs`): clippy
`-D warnings` clean; with fds 7 and 12 inherited, `--test pane` 28/28 three runs; `static_scan` 6/6; the fd test red
without the change. One full run had `output_drained_while_detached` fail "server did not bind" (3 s bind wait,
`tests/pane.rs:62-72`) right after a fresh build under load; 5/5 alone and 3/3 full runs passed after; recorded as a
watch item, not in scope.

## Rev 3 (verification finding, 2026-12-11)

Luna's run (rev 2 code) passed 10 pane runs but reported intermittent "inherited descriptors remain open". Claude
traced it on m4 in a scratch copy: first listing names `[0, 1, 2, 3, 7, 12]`, `fs::metadata("/dev/fd/12")` returned
EBADF (errno 9) although 12 was open, so 12 was filtered out, never closed, and the second listing found it (about 1 in 3
full pane runs with fds 7 and 12 inherited). `stat` through macOS `/dev/fd` is not reliable while many processes start.

Rev 3 drops the `metadata` filter: list `/dev/fd`, keep numbers ≥ 3, drop the iterator, close every one (the listing's
own handle is already closed; its `close` fails harmlessly). Verify with a second listing that must be exactly `[3]`
(its own directory handle; any inherited descriptor left open pushes the handle to another number or adds one), else
fail closed. Claude's scratch run: clippy clean; 15/15 full pane runs with fds 7 and 12 inherited, 30/30 each.

## Change

- `src/server/daemon.rs`:
  - `fn inherited_fds() -> Option<Vec<i32>>`: `std::fs::read_dir("/dev/fd")`; collect numeric names; drop the
    iterator; keep each n ≥ 3 for which `std::fs::metadata("/dev/fd/<n>")` still succeeds (this excludes the
    listing's own, now closed, handle). `None` if `/dev/fd` cannot be read.
  - First statement of `serve()`, before `flag::register`: for each listed n, `let _ = nix::unistd::close(n);`. Then
    list again: if `None` or non-empty, `report("t-rex serve: inherited descriptors remain open")` and return 1 (fail
    closed; also when `/dev/fd` is unreadable).
  - No `Command`, no shell, no env variable, no new crate or feature.
- `tests/pane.rs`:
  - `Server::start_with_inherited_fds(...)`: same as `start`, but the server is launched by
    `bash -c 'exec 7</dev/null; exec 12>/dev/null; exec "$0" serve' <t-rex bin>` so it inherits one single-digit and
    one two-digit descriptor (the test process's own descriptors do not change). Tests may use `Command` and `-c`
    (`static_scan.rs:93` scans `src/` only).
  - `sigterm_hangs_up_panes_and_cleans_up`: after `wait_exit`, read every frame until EOF; on failure the assertion
    message holds all frames, `p1`/`p2`, and `s.log_text()`. Assertions unchanged in meaning: two `pane_exited` then
    `bye`. Inspection-only (no mutant): the message must carry the frames and log.

## Files

- `src/server/daemon.rs`
- `tests/pane.rs`

## New tests (`tests/pane.rs`)

1. `inherited_fds_never_reach_pane` — `start_with_inherited_fds`; a pane running `fdcheck.pl` prints `FD_OK`. Red on
   `d3e3ea5`.
2. `inherited_fds_server_keeps_serving` — `start_with_inherited_fds`; `list` answers; a pane opens and its output is
   read; SIGTERM exits 0 and removes the socket.

Existing tests stay green unchanged, `tests/static_scan.rs` included (must not be edited), except
`sigterm_hangs_up_panes_and_cleans_up` (dump on failure only).

## Rules

- Gates (paste): `cargo fmt --check`; `cargo clippy --all-targets -- -D warnings`; `cargo test --locked`; `cargo deny
  check`; `cargo test --locked --test pane` 10 times, all green; all of it again with `TMPDIR` at a 98-character
  directory **and** inside `bash -c 'exec 7</dev/null; exec 12>/dev/null; …'` (the CI condition).
- No `unsafe`, no new crate or feature, no `Command` or shell in `src/`, no change to pane spawning. LF line endings.

## Definition of Done

- [ ] Gates pasted; each mutant applied, its test red, restored green (pasted).
- [ ] Last message lists every file changed; changes uncommitted.

## What NOT to do

- Do not update `memory-bank/`, commit, push, open a PR or skip hooks.
- Do not relax `#![forbid(unsafe_code)]`, add a crate or feature, use `pre_exec`, or re-exec through a shell.
- Do not edit `tests/static_scan.rs` or `tests/fixtures/`.
- Do not move the clean-up after `flag::register` or any other open.

## Contract readers

- Start-up order: `src/main.rs:33` dispatches `serve` before config load (unchanged); the clean-up runs before
  `flag::register` (`src/server/daemon.rs:34-43`, signal-hook opens a pipe), `ensure_dir`, `listen` and `setsid`.
- `tests/static_scan.rs:10`, `:72` (no shell, no `Command` in server code): unchanged, must stay green.
- Harness pid and stderr reads (`tests/pane.rs:79-84`, `:577`): unaffected (no exec, same process).
- New stderr line `t-rex serve: inherited descriptors remain open` (exit 1): no reader yet.

## Acceptance

```yaml
must:
  - id: M1
    text: A pane's shell sees only descriptors 0-2 even when the process that started t-rex serve had other descriptors open, single- or two-digit.
  - id: M2
    text: The server keeps running and serving normally after closing them; with none inherited it starts exactly as before.
  - id: M3
    text: If the SIGTERM test fails, its message shows every frame received and the server log (inspection).
must_not:
  - id: N1
    text: An inherited descriptor reaches a pane.   # red on d3e3ea5 (test 1); mutant: skip the close loop → test 1 red
  - id: N2
    text: The server runs on when descriptors could not be closed.   # mutant: skip the re-list check and close only fds < 10 → test 1 red (fd 12 reaches the pane)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    intent: "On my Mac, Claude shows a pane no longer sees a descriptor the launcher left open (it did before the fix), that the server keeps running normally, and that each sabotaged copy is caught."
  - id: E2
    kind: live
    proves: [M1]
    intent: "On GitHub, t-rex CI on the pushed fix is green on Ubuntu and macOS, three runs in a row, which also tells us whether the SIGTERM failure recurs."
```
