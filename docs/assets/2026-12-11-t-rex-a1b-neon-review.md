### Verdict: **READY WITH FIXES**

The core architecture (`t-rex serve` on A1a's locked listener, dedicated signal-unblocked spawner thread, `pty-process` + `vt100` without default features + `signal-hook` flags, single-client model, and file/scope boundaries) is sound and buildable in one worker run, **but rev 1 has 7 BLOCKING issues** that will cause implementation deadlocks/livelocks, impossible test assertions, or uncaught `must_not` mutants if dispatched as-is. Resolve B1–B7 (and ideally S1–S7) in rev 2 before writing intents.

---

### BLOCKING Findings

- **B1 — PTY `input` 1 s write timeout cannot be implemented as specified and makes `stalled_pane_input_does_not_block_others` mathematically impossible** (`Spec §2 Input`, `§Pins`, `§Tests: stalled_pane_input_does_not_block_others`, `§Acceptance N1`, [Cargo.toml](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/Cargo.toml#L13))
  1. **16 s stall vs 2 s test budget:** `§3` caps `input.data` at 65,536 bytes, so sending 1 MiB to a stalled pane takes at least 16 `input` frames. If the connection thread writes each frame synchronously to the PTY master with a 1 s timeout, 16 frames stall the connection thread for **~16 s**, blocking `input` to the second pane and failing the 2 s echo assertion.
  2. **No `set_write_timeout` on PTY fds and missing `nix` `poll` feature:** A PTY master fd is not a socket (`SO_SNDTIMEO` does not apply). Under `#![forbid(unsafe_code)]`, avoiding leaked helper threads blocked forever in `write()` requires `O_NONBLOCK` (`fcntl`) + `poll(2)`, which requires adding `"poll"` to `nix`'s features in `Cargo.toml` (missing from `§Pins`). Furthermore, `F_SETFL(O_NONBLOCK)` applies to the shared open file description, so the pane's reader thread also becomes non-blocking and must `poll` for `POLLIN`/`POLLHUP`.
  - **Fix:** Decouple pane input writes from the connection thread (e.g. a small bounded per-pane input queue drained with non-blocking `poll` + timeout, dropping immediately when the pane's input queue is full so a stalled pane never stalls the connection thread) and add `poll` to `nix`'s features in `§Pins`.

- **B2 — A 1000×1000 `full: true` snapshot (~11.5 MiB) exceeds the 4 MiB outbound queue cap (`needs_full` livelock), and split `full: true` frame semantics are undefined** (`Spec §3 Updates`, `§4 Slow and absent clients`, `§Tests: rows_frames_never_exceed_max_frame`)
  1. **Queue cap math:** Under the `[text, width, attrs]` encoding (`§3`), one 1000-column wide-character row (`500 × ["漢",2,{}]` + `500 × ["",0,{}]`, ~11.5 KiB; even plain ASCII is ~11.0 KiB) × 1000 rows encodes to **~11.5 MiB** (~12 frames ≤ `MAX_FRAME` of 1 MiB) — nearly **3× the 4 MiB outbound queue cap** (`§4`). Pushing all ~12 frames via `try_send` overflows the 4 MiB cap on frame 5, drops frames 5..12, and re-arms `needs_full = true`, causing a race or infinite livelock.
  2. **Ambiguous split-frame `full` flag:** `§3` splits `rows` across multiple frames without saying whether frames 2..N carry `full: true` or `full: false`. If a client clears its grid on `full: true`, frames 2..N wipe earlier rows; if only frame 1 has `full: true`, a dropped mid-snapshot frame leaves a torn screen.
  - **Fix:** Stream multi-frame snapshots incrementally as queue space frees (resumable row cursor per pane rather than dumping all 12 frames into `try_send` at once), and define exact split-frame `full` semantics in `§3` and [docs/ui-protocol.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/docs/ui-protocol.md).

- **B3 — `slow_client_never_blocks_panes` conflicts with the 5 s write timeout, `needs_full` wake-up trigger, and control-message delivery** (`Spec §4`, `§Tests: slow_client_never_blocks_panes`)
  1. **No wake-up after producer exits:** `§4` states *"when the queue has room again the next update for that pane is a `full: true` snapshot."* In `slow_client_never_blocks_panes`, the 16 MiB producer has **already exited** before the client resumes reading; there is no next parser change, so `full: true` will never be emitted unless draining the queue itself wakes the sender to flush `needs_full` panes.
  2. **5 s write timeout vs 20 s test window:** `§4` drops the client after a **5 s write timeout**. If writing 16 MiB takes > 5 s on slow CI (the test allows 20 s), the server disconnects the client before it resumes reading, so the same connection cannot read `full: true`.
  3. **Control/lifecycle messages on a full queue:** `§4` only defines `try_send` + `needs_full` for `rows` updates. If a flooding pane fills the 64-message / 4 MiB queue and then exits (or the client sends `list`/`new_pane`, or `SIGTERM` sends `bye`), `pane_exited`, synchronous replies, and `bye` must not be silently dropped.
  - **Fix:** Trigger `needs_full` flush when queue space becomes available (not only on future parser writes), ensure `pane_exited`/control replies/`bye` are never silently lost to a flooded `rows` queue, and align `slow_client_never_blocks_panes` with the 5 s timeout (either cap the pause < 5 s with a separate reconnect test for post-timeout recovery, or reconnect if disconnected).

- **B4 — Exited-pane lifecycle contradicts `output_drained_while_detached` and `server_exits_after_last_pane_closes`** (`Spec §1 Lifetime`, `§2 Draining & Close`, `§3 list & Updates`, `§Tests: output_drained_while_detached`)
  1. **Server exits before reattach:** `§1` exits the server when its last pane closes, and `§2` routes both natural EOF and `close_pane` through the same finish path. If `output_drained_while_detached` has only the 8 MiB producer pane, the server exits as soon as it finishes while detached — before the new client can connect.
  2. **Missed `pane_exited` while detached:** `§2` only says *"notify the client if attached"*, and `§3` `list` returns `alive` without `status`. Nothing specifies retaining exited panes or replaying `pane_exited` to a newly attached client, so *"a new client sees `pane_exited` code 0 for it"* is unspecified.
  3. **Attach push vs pull contradiction:** `§3` line 166 says *"Attaching, `snapshot`, and recovery ... send `full: true`"*, while `§4` line 178 says *"A later client gets `full: true` for every pane it asks about."*
  - **Fix:** Clarify that (a) server exits when 0 **alive** panes remain (`output_drained_while_detached` keeps a second pane open), (b) exited panes stay in the session with their exit status until delivered/closed (or capped), (c) attaching replays pending `pane_exited` events, and (d) pick one behavior for initial `full: true` on attach vs on `snapshot`.

- **B5 — Dual-reaper race (`SIGCHLD` vs reader `waitpid`), and `N5` `skip reaping` mutant is uncaught after server exit** (`Spec §1 Signals`, `§2 Draining`, `§Tests: sigterm_hangs_up_panes_and_cleans_up`, `§Acceptance N5`)
  1. **`waitpid` race:** `§1` assigns `SIGCHLD` to *"wake the reaper"* while `§2` has each pane's reader thread call `waitpid` on EOF/EIO. A central `waitpid(-1, WNOHANG)` reaper steals the child's exit status (causing `ECHILD` in the reader thread and racing with `std::process::Child`), whereas reaping only on EOF/EIO ignores `SIGCHLD` and leaves zombies whenever a grandchild holds the slave PTY fd open. Specify a single coordinated reaping mechanism (reap via each pane's `Child`/pid, store exit status on the pane so the reader still drains all buffered PTY output before emitting `pane_exited`).
  2. **Uncaught `N5` mutant (`skip reaping`):** Once `t-rex serve` exits on `SIGTERM`, the OS immediately reparents any unreaped zombie children to PID 1 (`launchd`/`init`), which reaps them instantly. Checking *"no zombies"* after server exit in `sigterm_hangs_up_panes_and_cleans_up` will **not** catch `skip reaping`.
  - **Fix:** Add an assertion (or dedicated test) that closes/exits one pane while a second pane keeps `t-rex serve` **running**, and verifies `kill(exited_pid, 0) == Err(ESRCH)` (`kill(zombie, 0)` succeeds on both Linux and macOS, deterministically catching `skip reaping`).

- **B6 — Test fixture `"/usr/bin/perl -e ..."` passed as `SHELL` contradicts `§2` shell resolution** (`Spec §2 Shell`, `§Tests` lines 200, 218)
  1. `§2` requires `$SHELL` to be an absolute, existing regular executable file spawned via `Command::new(shell)` with **no arguments** (never `-c`, no word-splitting). Passing `"/usr/bin/perl -e ..."` as `SHELL` will fail `metadata`/`access` checks and fall back to the passwd shell.
  2. In `child_sees_only_fds_0_to_2` (line 218), opening `/dev/fd` in Perl (`opendir`) allocates fd 3 for the directory handle itself, so `/dev/fd` contains `0, 1, 2, 3` unless the script excludes `fileno($dh)`.
  - **Fix:** Specify that tests write executable `#!/usr/bin/perl` fixture scripts (`0700`) inside the test tempdir and pass each script's absolute path as `SHELL`, and exclude `fileno($dh)` when listing `/dev/fd`.

- **B7 — `N2` mutant `eprintln the input` is not caught by any named test** (`Spec §Tests`, `§Acceptance N2`)
  - `N2` includes mutant `eprintln the input` (and forbids input bytes, raw pane bytes, or cell text on stderr/logs), but none of the 22 named tests captures and asserts on server stderr/stdout for leaked input/output/cell content (only `serve_as_group_leader_keeps_group_and_says_so` checks stderr, for its warning line).
  - **Fix:** Require `pane_echoes_input` and `stalled_pane_input_does_not_block_others` to send a unique sentinel string and assert it never appears in server stderr or stdout (and `unknown_and_malformed_messages_answered_not_fatal` to assert invalid payloads are not reflected in `error.msg` or stderr).

---

### SHOULD Findings

- **S1 — Missing socket `shutdown(Shutdown::Both)` hook across the `Read + Write` boundary** (`Spec §Pins & gate changes`, `§4`, `§Files: src/server/listen.rs`, [src/server/listen.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/src/server/listen.rs#L125-L148), [tests/static_scan.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/tests/static_scan.rs#L20))
  - `session.rs` cannot name `UnixStream` and receives `(R: Read, W: Write)` from `try_clone()`. Dropping `W` on a 5 s writer timeout (or dropping `R` on `detach`/`SIGTERM`) does **not** close the underlying fd while the other half is open, leaving the reader thread blocked indefinitely in `read_frame` (no read timeout) and the client socket open.
  - **Fix:** Have `listen.rs` pass a `shutdown: impl Fn() + Send + Sync + 'static` callback (calling `UnixStream::shutdown(Shutdown::Both)`) into `session`.

- **S2 — Missing pane count cap required by parent threat model** (`Appendix B` line 329 vs `Spec §2`)
  - Appendix B requires *"caps (numbers in the child specs): scrollback lines × panes, OSC/DCS/APC string length, **pane count**"*. A1b specifies no maximum pane count (e.g. max 64 panes, returning `{"t":"error","msg":"too many panes"}`).

- **S3 — Protocol table and `interface` gaps** (`Spec §3`, `§Acceptance interface`, [docs/ui-protocol.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/docs/ui-protocol.md))
  - `pane_created` and `panes` are omitted from the `server → client` rows of the table and from `Acceptance.interface`, and the JSON key holding the array in `panes` (e.g. `{"t":"panes","panes":[...]}`) is unspecified.
  - Specify error replies for unknown/exited `pane` IDs, `input.data.len() > 65536`, non-byte `data` values, and whether `env`/`cwd` are required in `new_pane`.
  - **Cursor-only updates:** `§3` only sends when row hashes differ; if only `cursor` or `cursor_visible` changes (e.g. `CSI H`, `CSI ?25l`, readline arrow keys), specify sending `rows: []` with updated cursor fields, and invalidate per-client row hashes on resize.
  - **Cell encoding clarity:** `§3` lists `"default"` as a value for `fg`/`bg` while stating `attrs` has *"only the non-default keys"*; also clarify that unwritten/blank `vt100` cells have `text: ""` and `width: 1` (not `0`, which is solely for `is_wide_continuation()`), and state 0-based indexing for `y` and `cursor`.

- **S4 — Combining-mark flood can violate `N2` (single row > `MAX_FRAME`)** (`Spec §3` lines 158–165, `§Acceptance N2`, `Appendix B` line 321)
  - Because `clean_cell` (which caps combining marks per cell) is deferred to B1, a hostile pane emitting hundreds of combining marks per cell in a 1000-column pane can push a single encoded row past `MAX_FRAME` (1 MiB). Add a defensive per-cell byte/combining-mark cap on serialization so a single row is guaranteed to fit in `MAX_FRAME`.

- **S5 — Orderly exit `bye` flush race, `SIGHUP` must not use `SIG_IGN`, and `killpg` PID-reuse guard** (`Spec §1`, `§2 Close`, `§Tests: sigterm_hangs_up_panes_and_cleans_up`)
  - On `SIGTERM`, enqueuing `bye` and immediately exiting `main()` races with the writer thread flushing `bye`; stop pane updates, enqueue `bye`, and flush/join the writer thread (with a short bounded timeout, e.g. 500 ms) before removing the socket and exiting.
  - Explicitly note `SIGHUP` must be caught via `signal-hook` flag and **never** `SIG_IGN` (`SIG_IGN` survives `execve()` and would break `SIGHUP` in `close_pane` and shutdown).
  - Never call `killpg` on an already-reaped pane PID.

- **S6 — `cwd` fallback under empty `HOME`, `SHELL` symlink/exec checks, and NUL bytes in `env`** (`Spec §2`, `§Tests: no_agent_no_settings_works`)
  - `no_agent_no_settings_works` runs with `HOME` empty; specify `cwd` fallback as `getpwuid` home dir → `/` (not `std::env::var("HOME")`).
  - Specify `fs::metadata` (follow symlinks, since `/bin/sh` on Debian and Homebrew shells on macOS are symlinks) + `nix::unistd::access(path, AccessFlags::X_OK)` (rather than raw `mode & 0o111 != 0`).
  - Drop `env` pairs whose value contains `\0` (prevents `Command::spawn` `InvalidInput` error) and confirm `Command::env_clear()`.

- **S7 — `scrollback_capped` must be a unit test, and Linux `rust:1-slim` CI portability** (`Spec §Tests` lines 209, 215, 217)
  - The A1b protocol exposes only visible rows, so `scrollback_capped` cannot observe scrollback over the socket; mark it as a unit test exercising `session.rs`'s pane parser constructor (`2000` constant).
  - In `slow_client_never_blocks_panes`, `rust:1-slim` does not ship `ps` (`procps`) by default; read `/proc/<pid>/status` (`VmRSS`) on Linux and use `/bin/ps -o rss= -p <pid>` on macOS.
  - In `resize_clamped`, `sys/ioctl.ph` is absent on `rust:1-slim` and macOS; use OS-specific `TIOCGWINSZ` constants (`0x5413` Linux, `0x40087468` macOS) in the Perl fixture.

---

### NIT Findings

- **N1 — `tests/static_scan.rs` substring check and file list** ([tests/static_scan.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/tests/static_scan.rs#L74-L98)): `s.contains("Command")` is a substring match across all `src/**/*.rs` (including `#[cfg(test)]` and comments), so `daemon.rs`/`session.rs`/`main.rs` must avoid the token `Command`. Add `"server/pty.rs"` to the required-files list (`:89-98`) and add a unit test in `static_scan.rs` for the `server/pty.rs` allowlist.
- **N2 — Rejection write timeout on second client** (`Spec §3 One client`): apply a short write timeout (e.g. 2 s) when writing `{"t":"error","msg":"another client is attached"}` so a non-reading second client cannot leak a handshake thread.
- **N3 — `T_REX_SERVE_IDLE_SECS` in non-idle tests** (`Spec §1`, `§Tests`): keep `T_REX_SERVE_IDLE_SECS` generous (e.g. 10–15 s) outside `server_exits_when_idle_without_panes` to avoid slow-CI flakes, and unit-test invalid values (`0`, `31`, non-integer) falling back to 30 s.
- **N4 — Socket cleanup on `setsid` error and `pts` drop** ([src/server/listen.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/src/server/listen.rs#L33-L38)): `Listener` intentionally has no `Drop` unlink (`tests/socket.rs::stale_socket_replaced_under_lock`), so `daemon.rs` must unlink `sock` while still holding the lock on every exit path (including idle exit and non-`EPERM` `setsid` failure). Drop `pts` right after `Command::spawn(&pts)` so EOF/EIO triggers on child exit.
- **N5 — Minor Files/A2 notes** ([src/lib.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b-spec/src/lib.rs#L8)): `src/lib.rs` already has `pub mod server;` and may not need modification; A2/B1 will later add terminal mode flags (`bracketed_paste`, `application_cursor`, `mouse_mode`) to `rows` (safe to omit in A1b since unknown keys are ignored).

---

### Completion Report

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files changed:** None (read-only review; working tree untouched)
- **Test output (`env -i`) / shellcheck:** N/A — read-only review task (*"Read-only: do not edit any file, commit, or run anything that starts a server or touches the network"*); no `.sh` or source files modified.
- **Credentials / secrets:** Confirmed none added (no files changed).
- **Tests preserved:** Confirmed no test was deleted or weakened (no files changed).
