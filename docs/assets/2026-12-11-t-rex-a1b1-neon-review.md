## Review — t-rex v0.0.2 child A1b-1 server and panes spec (rev 2)

**Verdict:** `READY WITH FIXES`

The rev 2 rewrite resolves the major rev 1 architectural hazards (splitting A1b-2 out, per-pane input writer thread + `try_send`, single `Child::try_wait` reaper, streaming `part`/`last` snapshots, `FORK_LOCK` around macOS accept + spawn, `setsid` before accept, `signal_hook::flag` without `SIG_IGN`, `writeln!` stderr hygiene, pane cap, static scan rules, and scope fit). All checked A1a files ([src/server/listen.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/server/listen.rs), [src/wire.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/wire.rs), [src/runtime.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/runtime.rs), [src/client/connect.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/client/connect.rs), [src/main.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/main.rs), [Cargo.toml](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/Cargo.toml), [Cargo.lock](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/Cargo.lock), [deny.toml](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/deny.toml), [tests/static_scan.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/static_scan.rs), [tests/wire.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/wire.rs), [tests/init.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/init.rs), [tests/socket.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/socket.rs), [docs/ui-protocol.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/docs/ui-protocol.md), and `nix-0.32.0` in the local cargo registry) align cleanly with the Files table and scope.

However, four **BLOCKING** issues remain (an unimplementable reader-timeout requirement under the crate/flag bans, two `N1` mutants that escape their named tests, and a cross-thread race / channel-overflow hole in finished-pane reporting) plus six **SHOULD** and five **NIT** findings.

---

### BLOCKING

1. **Reader thread's 200 ms post-reap stop is unimplementable without `poll` or `O_NONBLOCK`**
   - **Where:** Spec `Pins` (line 97), `§2 Draining` (lines 174–176), `What NOT to do` (lines 372–373); [src/lib.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/lib.rs#L1), [src/main.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/main.rs#L1).
   - **Issue:** `§2 Draining` requires a reader thread doing a **blocking** `read` via `&Pty` to stop *"on EOF/EIO, or 200 ms after the lifecycle thread marks the child reaped (a background job holding the slave cannot keep a pane open)"*. At the same time, `Pins` forbids `nix`'s `poll` feature (`"No poll feature and no O_NONBLOCK on the PTY"`), `What NOT to do` forbids `O_NONBLOCK` on a PTY, `unsafe`, and extra crates, and the crate enforces `#![forbid(unsafe_code)]`. If a background job holds the slave PTY open without writing, a blocking `read(&Pty)` never returns, and safe Rust with `Arc<Pty>` provides no way to interrupt or time it out.
   - **Fix:** Enable `nix` feature `"poll"` (it has zero extra dependencies in `nix 0.32.0`, keeps `#![forbid(unsafe_code)]`, and avoids `O_NONBLOCK` on the PTY) so the reader uses `nix::poll::poll` on `pty.as_fd()` with a short timeout (e.g., 50 ms) before calling `read`, checking the 200 ms post-reap deadline on timeout (retrying `EINTR`). Alternatively, drop the 200 ms post-reap stop requirement.

2. **`N1` mutant `"lifecycle thread uses a blocking send for pane_exited"` is NOT caught by Test 5**
   - **Where:** Spec `§2 Lifecycle` (lines 183–184), `Test 5` (lines 303–307), `Acceptance N1` (lines 417, 442).
   - **Issue:** Test 5 (`stalled_client_does_not_stall_reaping`) has only **one** exiting pane (exiting 3 after 1 s). Under `§2 Lifecycle`, the lifecycle thread calls `Child::try_wait()` first (reaping that pane immediately at ~1.05 s) and *then* enqueues `pane_exited`. Under the mutant, the lifecycle thread blocks in `send(pane_exited)` **after** the only exiting pane is already reaped, so `kill(pid, 0)` still returns `ESRCH` within 3 s and RSS stays < 200 MB. The mutant passes Test 5.
   - **Fix:** Add a **second** exiting pane in Test 5 (e.g., pane A exits at ~0.5 s after the writer channel is saturated, pane B exits at ~1.0 s) and assert `kill(pid_b, 0)` returns `ESRCH` within 3 s (while the default 5 s write timeout still stalls the writer). Under the mutant, reaping pane A blocks the lifecycle thread on `send`, leaving pane B as an unreaped zombie past 3 s.

3. **`N1` mutant `"release the attach slot only after the read thread exits"` escapes Test 6 (and Test 6 can also miss omitting `closer()`)**
   - **Where:** Spec `§4 Ending an attachment` (lines 248–255), `Test 6` (lines 308–311), `Acceptance N1` (lines 417, 442).
   - **Issue:**
     1. In Test 6 (`T_REX_SERVE_WRITE_TIMEOUT_MS=300`, assert new client attaches within 5 s), when the writer times out it calls `closer()` (`shutdown(Both)`) and drops `rx`, waking the read thread in microseconds. Releasing the attach slot *after* the read thread exits still completes around ~300.1 ms — well inside the 5 s window — so the mutant survives. (In Test 2, it is only a microsecond scheduling race and not reliably red.)
     2. Conversely, because Test 6 *"floods `snapshot` requests without reading"*, the read thread is likely blocked on `tx.send(...)` rather than `read_frame()`. Dropping `rx` on write timeout unblocks `tx.send(...)` even if `closer()` (`shutdown(Both)`) was omitted entirely.
   - **Fix:** Adjust Test 6 so the stalled client sends only enough `snapshot` requests to stall the writer while allowing the read thread to finish `send()` and return to blocking `read_frame()` (keeping client 1's socket open and silent). Replace the flaky mutant with `"omit closer() / shutdown(Both) on write timeout"` (which deterministically leaves the read thread stuck in `read_frame()` past 5 s in Test 6).

4. **Cross-thread race and >16 overflow in finished-pane reporting vs removal**
   - **Where:** Spec `§2 Finished panes` (lines 187–190), `§4 Writing to the client` (lines 241–247), `Test 3` (line 299).
   - **Issue:**
     1. `§2` requires keeping a finished pane *"until a `pane_exited` for it has been written to a client"*, while Test 3 sends `list` immediately after receiving `pane_exited` and asserts the pane is gone. If the implementation removes the pane *on enqueue*, a stalled/disconnected client loses `pane_exited` before `write_frame` runs (violating M2). If the writer thread removes the pane *after `write_frame` returns*, the client can read `pane_exited` from the kernel socket buffer and send `list` before the writer thread acquires the pane-map lock — causing intermittent Test 3 failures.
     2. Pane cap is 64 while the writer channel holds 16 frames, and `§2` line 189 does not specify whether on-attach pushes use blocking `send` (connection thread) or `try_send`. Using `try_send` silently drops unreported exits past 16 even for a healthy attaching client.
   - **Fix:** Specify that on attach, the connection thread pushes unreported finished panes with blocking `send` before entering the read loop; mark queued `pane_exited` panes `in_flight` for that attachment (hidden from that attachment's `list`, since `panes` is strictly ordered after `pane_exited` in the FIFO writer queue); remove them from the map after `write_frame` succeeds; and clear `in_flight` on writer error/disconnect so the next attach receives them.

---

### SHOULD

1. **Orderly exit step 4: `shutdown(Both)` vs flushing `pane_exited`/`bye`, duplicate `pane_exited`, and spawner drain**
   - **Where:** Spec `§1 Orderly exit` (lines 134–141), `§4` (lines 239–246), `Tests 16, 19, 20` (lines 333–342).
   - **Issue:** Calling `closer()` (`shutdown(Both)`) during orderly exit to wake the connection thread shuts down the write half and races writing `pane_exited` and `bye`; waiting for flush via `JoinHandle::join()` would block up to the 5 s write timeout instead of 500 ms. Also, on last-pane exit (Tests 16, 19), `pane_exited` was already enqueued on reap, so step 4 must not enqueue a duplicate. Finally, step 1 should stop accepting new `new_pane` requests and drain/join the spawner thread before step 2 (`SIGHUP`) so an in-flight spawn cannot escape `SIGHUP`/`SIGKILL`.
   - **Fix:** Send a `ByeAndFlush` message to the writer thread (which writes queued frames + `bye`, signals a flush channel/condvar waited on for ≤ 500 ms, then exits), deduplicate already-enqueued `pane_exited` frames, and drain the spawner before step 2.

2. **Debug-mode timing for Test 5 (`unbounded writer channel` mutant & channel saturation) and snapshot copy RSS**
   - **Where:** Spec `§2 Locking` (line 192), `Test 5` (lines 303–307), `Test 7` (lines 312–315).
   - **Issue:** `cargo test` runs at `opt-level = 0`. A blank 1000×1000 pane is ~10 MB (~11 frames) per snapshot. On slower CI runners in debug mode, cloning + serializing 1,000,000 cells may take 300–500 ms per snapshot, which risks (a) not saturating the 16-frame channel before the exiting pane dies, and (b) not crossing 200 MB RSS within 4 s under the `unbounded writer channel` mutant. Additionally, cloning 1,000,000 cells into heap `String`s under `§2 Locking` (~64 MB) on top of `vt100`'s ~40 MB grid + 16 MB channel puts normal RSS close to 200 MB.
   - **Fix:** Populate Pane 1 in Test 5 with styled text (so each snapshot is ~40–100 MB, saturating the 16-frame channel in 1 snapshot and crossing 200 MB quickly under the mutant), and keep the snapshot copy representation compact (or copy row-by-row under brief pane-mutex locks).

3. **Exact JSON strings for `modes.mouse_mode` and `modes.mouse_encoding` are unspecified**
   - **Where:** Spec `§3 Modes` (lines 223–224), `Contract readers` (line 386).
   - **Issue:** `vt100`'s `MouseProtocolMode` and `MouseProtocolEncoding` are Rust enums, and `docs/ui-protocol.md` is a contract read by A1b-2 and A2, yet §3 omits their exact wire strings.
   - **Fix:** Pin the exact wire values in §3 (e.g., `mouse_mode`: `"none" | "press" | "press_release" | "button_motion" | "any_motion"`; `mouse_encoding`: `"default" | "utf8" | "sgr"`).

4. **Second-client 2 s write timeout conflicts with `session.rs` not naming `UnixStream`**
   - **Where:** Spec `§3 One client` (lines 231–232), `§4` (lines 236–240); [tests/static_scan.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/static_scan.rs#L20).
   - **Issue:** `§4` has `listen.rs` set the write timeout to 5 s (or `T_REX_SERVE_WRITE_TIMEOUT_MS`, e.g., 300 ms in Test 6) *before* handing generic read/write halves to `session.rs`. Because `session.rs` cannot name `UnixStream`, it cannot change the timeout back to 2 s when refusing a second client.
   - **Fix:** Have `listen.rs` keep a 2 s write timeout through handshake + `try_attach` refusal, then switch to the session write timeout only if the client acquires the attach slot (or state that refusal uses the stream's configured write timeout).

5. **Signal-flag registration order is omitted from §1 start-up order**
   - **Where:** Spec `§1` (lines 113–127), `Tests 13, 15, 20`.
   - **Issue:** `§1` specifies `runtime_dir` → `listen()` → `setsid()` → `chdir("/")` → accept loop, without placing `signal_hook::flag::register` in that sequence.
   - **Fix:** State that `SIGTERM`/`SIGINT`/`SIGHUP`/`SIGCHLD` flags are registered before entering the accept loop (ideally before `listen()` or right after `setsid()`), so handlers are guaranteed active before any client can connect.

6. **Readiness synchronization for `SIGHUP`-ignoring fixtures (Tests 19 & 20) and `killpg` thread ownership**
   - **Where:** Spec `§2 Lifecycle` (lines 182–186), `Tests 19 & 20` (lines 337–342).
   - **Issue:** Sending `close_pane` or `SIGTERM` immediately after `pane_created` can race the fixture before it installs `trap '' HUP`, killing it with `signal: 1` (flaking Test 19 and letting the N5 `"skip the SIGKILL escalation"` mutant pass Test 20). Also, `§2 Lifecycle` should explicitly state that `close_pane` dispatches `killpg` through the lifecycle thread (never calling `killpg` on a cached PID from the connection thread) so `killpg` and `try_wait()` are strictly serialized.
   - **Fix:** Require the `SIGHUP`-ignoring fixture to emit a ready marker after installing the trap and wait for it before sending `close_pane`/`SIGTERM` (optionally spawning a grandchild in the same process group to also verify `killpg` over `kill`), and state that only the lifecycle thread calls `killpg`.

---

### NIT

1. **Non-blocking accept placement (`listen.rs`):** Make sure `set_nonblocking(true)` is called only in the new accept-loop function (as `serve_handshakes` does at [src/server/listen.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/src/server/listen.rs#L126)), **not** in `listen()` itself — five tests in [tests/socket.rs](file:///Users/cliang/.local/share/k3d-manager/worktrees/v0.0.1/review-trex-a1b1-spec/tests/socket.rs#L51) expect `l.accept()` to block. Also drain ready connections until `WouldBlock` (releasing `FORK_LOCK` after each `accept`) before sleeping 50 ms.
2. **Test 10 (`resize_clamped`) on `1×1`:** Printing `stty size` (`"1 1\n"`) on a `1×1` screen scrolls off the 1×1 viewport into scrollback, leaving the snapshot blank; write `stty size` to a file (or test `(0, 5000)` / `(5000, 0)`), and avoid long `sleep` in `#!/bin/sh` because Debian `dash` defers `SIGWINCH` traps until foreground external commands exit.
3. **`close_pane` edge states (`§2`/`§3`):** Clarify that `close_pane` on a finished (unreported) pane returns `error` `pane exited`, and a duplicate `close_pane` during the 2 s escalation window is a no-op (does not reset the 2 s timer).
4. **Test 27 wording & fixture `PATH`:** When both `HOME` and `XDG_CONFIG_HOME` are empty, `config_path(None)` has no default config path; split Test 27 into (a) empty `HOME`/`XDG_CONFIG_HOME` and (b) `HOME` set with a broken `.config/t-rex/sources.json`. Also remember `env_clear()` omits `PATH`, so `#!/bin/sh` fixtures calling `cat`/`stty`/`sleep` should either receive `PATH` in pane `env` or use absolute paths / `#!/usr/bin/perl`.
5. **Minor implementation notes:** Retry `ErrorKind::Interrupted` (`EINTR`) in the PTY reader loop; check `child.try_wait()` before signalling in the test guard's `Drop`; note that >15 live panes on `SIGTERM` can overflow the 16-frame writer channel under `try_send` (not hit by Test 20's 2 panes).

---

### Completion Report

- **Machine verified:** `m4-air.local`
- **Files modified:** None (blind, read-only review; `git status --short` clean)
- **Test output:** N/A (read-only review; spec prohibits editing files or starting servers)
- **shellcheck output:** N/A (no `.sh` files touched)
- **Credentials/tokens/secrets check:** Confirmed — zero files modified and no credentials, tokens, or secrets present.
- **Tests intact:** Confirmed — no test was deleted or weakened.
