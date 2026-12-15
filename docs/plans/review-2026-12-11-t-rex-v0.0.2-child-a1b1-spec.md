# Review brief — t-rex v0.0.2 child A1b-1 server and panes spec, rev 2 (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the spec on its own and against the t-rex code
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved", to "Do you approve intents E1 and E2 for t-rex A1b-1, and should I run a Neon review of rev 2 before dispatching it to Luna?").
**Spec:** [`t-rex-v0.0.2-child-a1b1-server-panes.md`](t-rex-v0.0.2-child-a1b1-server-panes.md)

**Intent:** An independent reviewer confirms the rewritten A1b-1 spec is safe and buildable in one worker run before it
goes to the worker: panes, clients and the reaper cannot block each other, children start clean, the server survives
its terminal and cleans up, and every must-not rule has mutants that its named test catches.

## Task

Review the spec (Appendix A) read-only against `wilddog64/t-rex` branch `v0.0.2` (head `361b1b1`): `src/main.rs`,
`src/server/listen.rs`, `src/wire.rs`, `src/runtime.rs`, `src/client/connect.rs`, `Cargo.toml`, `deny.toml`,
`tests/static_scan.rs`, `tests/wire.rs`, `tests/init.rs`, `tests/socket.rs`, `docs/ui-protocol.md`, the crate sources
for `pty-process 0.5.4`, `vt100 0.18.1`, `signal-hook 0.4.6` and `nix 0.32.0` if present in the cargo registry, and the
parent plan excerpts (Appendix B). Report BLOCKING / SHOULD / NIT findings with the spec section or file:line, and a
verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY.

Rev 1 was reviewed and split; rev 2's last section lists how each rev 1 finding was handled. Check those fixes hold, and
look for new problems the rewrite introduced. Focus:
- **Concurrency:** per-pane input writer threads and `try_send`; the lifecycle thread (one reaper via `Child::try_wait`,
  50 ms flag polling, SIGKILL escalation); the per-attachment writer channel (16 frames) and who may block on it; the
  closer and slot release; the fork lock with a non-blocking accept loop; lock order. Deadlocks, lost `pane_exited`,
  livelocks, memory bounds.
- **Process hygiene:** start-up order (`setsid` before accept, `chdir("/")`), exit codes, signal flags, no `SIG_IGN`,
  stderr never panics, socket removal under the lock, orderly exit order and timings.
- **Protocol:** request/reply completeness for A2, `screen` parts and `last`, `modes`, fixed error strings, finished-pane
  retention and attach push.
- **Tests and mutants:** each of the 29 named tests is implementable on Linux (rust:1-slim, GitHub ubuntu) and macOS;
  each must_not mutant is caught by the named test and not by an earlier failure; timing flakiness; process leaks.
- **Scope:** fits one worker run; nothing outside the Files table must change; nothing from A1b-2/A2/B1/C leaked in.

## Files

| File | Use |
|---|---|
| Appendix A below (verbatim copy of `docs/plans/t-rex-v0.0.2-child-a1b1-server-panes.md` in k3d-manager) | the spec under review |
| Appendix B below (parent plan excerpts) | design rules, threat model, crate proof |
| `src/server/listen.rs`, `src/main.rs`, `src/wire.rs`, `Cargo.toml`, `tests/static_scan.rs` | code it changes |
| `src/runtime.rs`, `src/client/connect.rs`, `deny.toml`, `tests/wire.rs`, `tests/init.rs`, `tests/socket.rs`, `docs/ui-protocol.md` | code it relies on |

## What NOT to Do

- Read-only: do not edit any file, commit, or run anything that starts a server or touches the network.
- Report findings only; do not rewrite the spec.

## Appendix A — the spec under review (verbatim)

# t-rex v0.0.2 child A1b-1 — PTY server and panes (rev 2)

**Status:** READY — rev 2, 2026-12-11 (Claude); intents approved; dispatch after the Neon blind review of rev 2
**Intent approved:** operator, 2026-12-11
Intents approved: A1b-1 E1, E2 (operator: "approved", to "Do you approve intents E1 and E2 for t-rex A1b-1, and should I run a Neon review of rev 2 before dispatching it to Luna?").
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children: A1b split into A1b-1 and A1b-2; threat model; crate proof result)
**Split from:** [`t-rex-v0.0.2-child-a1b-pty-server.md`](t-rex-v0.0.2-child-a1b-pty-server.md) rev 1 (Fable NOT READY, Neon READY WITH FIXES:
[`docs/assets/2026-12-11-t-rex-a1b-fable-review.md`](../assets/2026-12-11-t-rex-a1b-fable-review.md),
[`docs/assets/2026-12-11-t-rex-a1b-neon-review.md`](../assets/2026-12-11-t-rex-a1b-neon-review.md)). A1b-2 (pushed row updates, per-client
updater, slow-client recovery) is specced after this child lands.
**Depends on:** A1a, VERIFIED (t-rex `fe5e489f` + `361b1b11`, branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Approval:** operator 2026-12-11: "so can you write up A1b spec and have fable/neon reviewed then send me intent?"; split
approved 2026-12-11: "approved" (to "Do you approve splitting t-rex child A1b into A1b-1 (server and panes) and A1b-2
(live updates)?")

## Goal

`t-rex serve` (internal; started by `t-rex attach` in A2, or by hand and by tests) owns the panes: each pane is a real
PTY running the user's shell, with a server-side `vt100` screen and a capped scrollback. It speaks a **request/reply**
protocol to one attached client at a time: open a pane, send input, resize, close, list, ask for a full screen
(`snapshot`), detach. The server pushes only two things unasked: `pane_exited` and `bye`. Pane output is always drained,
attached or not; a pane that does not read its input, or a client that does not read its replies, never blocks another
pane, the reaper or the server. The server runs in its own session with no controlling terminal, survives the terminal
closing, and exits when its last live pane is gone. Everything is tested headless with a test client.

Out of scope (A1b-2 or later): pushed `rows` updates, coalescing, row-hash diffs, per-client updater and outbound
update queue, `needs_full` recovery. Also out: UI, prefix key, copy mode (A2, B2), query replies, OSC 52/7501,
`clean_cell` (B1), secret-state detection (C).

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file; degrade, never refuse to start. `serve` runs before any config load.
4. Password prompts are human-only: no code here reads prompt text; no input byte, output byte or cell text is logged.

## Pins and gate changes (from the A1a crate proof, `docs/assets/2026-12-11-t-rex-a1a-crate-proof.txt`)

| Crate | Pin | Why |
|---|---|---|
| `pty-process` | `=0.5.4`, `default-features = false` (no `async`) | PTY + `setsid` + controlling tty in the crate; master and pts opened `NOCTTY`; `env_clear`, `current_dir`, `Pty::resize`; `impl Read/Write for &Pty` (`blocking/pty.rs:67-81`) |
| `vt100` | `=0.18.1`, **`default-features = false`** | server-side screen; without `std` its OSC buffer is capped at 1024 bytes |
| `signal-hook` | `=0.4.6` | SIGTERM/SIGINT/SIGHUP/SIGCHLD as flags (`signal_hook::flag`); installs handlers, blocks nothing, `SA_RESTART` |
| `nix` | `=0.32.0`, features add `process`, `signal` (keep `socket`, `fs`, `user`) | `setsid`, `getsid`, `killpg`, `kill`, `getpwuid`, `access`, `fcntl` |

- No `poll` feature and no `O_NONBLOCK` on the PTY: input goes through a per-pane writer thread (§2 Input), so no write
  timeout on a PTY is needed (`pty-process` exposes non-blocking only under `async`, `sys.rs:49`).
- `deny.toml`: unchanged. `cargo deny check` stays green.
- `tests/static_scan.rs`: `Command` allowed in `src/source.rs` and `src/server/pty.rs` only (the scan is a substring
  match, so no other file may contain the token, including names like `ClientCommand`). New rule: no `println!`,
  `eprintln!`, `print!` or `eprint!` anywhere under `src/server/` (they panic when the stream is gone; use
  `let _ = writeln!(io::stderr(), ...)`). `SOCKET_FILES` stays `server/listen.rs`, `client/connect.rs`, `wire.rs`.
- `#![forbid(unsafe_code)]` stays in `main.rs` and `lib.rs`.

## Change

### 1. `t-rex serve` (`src/main.rs`, `src/server/daemon.rs`)

- `args()` gains `serve` as the only argument (`t-rex serve x` is a usage error). The usage text stays byte-identical,
  so `tests/init.rs::init_usage_errors` passes untouched. `serve` is dispatched **before** `load(config)`
  (`src/main.rs:182`), so a broken config file never stops the server.
- Start-up order: runtime dir (A1a `runtime_dir()` + `ensure_dir`), lock and bind (A1a `listen()`), then `setsid()`,
  then `chdir("/")`, then the accept loop. Nothing is accepted before `setsid` returns.
  - `setsid` success → no controlling terminal.
  - `EPERM` (already a process-group leader) → keep the group, write one stderr line
    `t-rex serve: already a process-group leader; running without a new session`, continue.
  - Any other failure → remove the socket (under the lock), exit 1.
- Exit codes: 0 orderly exit (signal, last pane gone, idle); 1 start-up failure; 3 another server already holds the lock
  (A1a `RuntimeError::ServerRunning`), so A2's launcher can tell "already running" from "broken". Each start-up failure
  writes one fixed stderr line naming the error kind, never a path's contents.
- Signals: `signal_hook::flag` only. No handler does work; no signal is blocked in any thread; `SIGHUP` is caught as a
  flag, **never** set to `SIG_IGN` (an ignored disposition survives `exec` into panes).
  - `SIGTERM`, `SIGINT` → orderly exit.
  - `SIGHUP` → write `t-rex serve: SIGHUP ignored` to stderr once; keep serving.
  - `SIGCHLD` → the lifecycle thread reaps (§2 Lifecycle).
  The lifecycle thread checks the flags every 50 ms.
- Every stderr write is `let _ = writeln!(io::stderr(), ...)`: a closed or broken stderr never panics the server.
  Mutexes are locked with `unwrap_or_else(|e| e.into_inner())` (as `listen.rs:76` does).
- Lifetime:
  - The server exits when no **live** pane remains after at least one was created (finished panes waiting to be reported
    do not keep it alive), or when no pane has been created within the idle window after start (30 s).
  - `T_REX_SERVE_IDLE_SECS`, integer 1..=30, shortens the window; any other value is ignored and 30 is used.
- Orderly exit, in this order:
  1. Stop accepting.
  2. `SIGHUP` each unreaped pane's process group (`killpg`).
  3. Reap for up to 2 s; `SIGKILL` the groups of panes still unreaped; reap.
  4. Enqueue `pane_exited` for each, then `bye`, to an attached client; wait up to 500 ms for its writer to flush.
  5. Remove the socket while still holding the lock (`Listener` gains `remove_socket(&self)`; it has no `Drop` unlink,
     and must not gain one, see `tests/socket.rs::stale_socket_replaced_under_lock`).
  6. Release the lock; exit 0.

### 2. Panes (`src/server/pty.rs`, `src/server/session.rs`)

- **Shell** (from the pane's `env`, never the server's own):
  1. `SHELL` if it is absolute, has no NUL, `fs::metadata` (follows symlinks) shows a regular file, and
     `nix::unistd::access(X_OK)` passes.
  2. Else the passwd shell (`getpwuid(getuid())`) under the same checks.
  3. Else no pane: reply `error` `no usable shell` (the server keeps running).

  Never a literal shell name, never `-c`; the shell gets no arguments.
- **Working directory:** the client's `cwd` if absolute, NUL-free and an existing directory; else the passwd home
  directory if it is one; else `/`. Never the server's `HOME` variable.
- **Environment:** `env_clear()`, then exactly the client's `env` pairs.
  - Names must match `^[A-Za-z_][A-Za-z0-9_]*$` and values must have no NUL; at most 512 pairs and 64 KiB in total.
    Any other pair is dropped.
  - Then overwritten: `TERM=xterm-256color`, `T_REX_PANE=<pane id>`, and every other `T_REX_*` name removed.
  - Nothing from the server's own environment reaches a pane.
- **Spawn:** one dedicated spawner thread that never blocks signals does `pty_process::blocking::open()`, `resize`, and
  `Command::new(shell)...spawn(pts)`, then drops `pts` at once (so the reader sees EOF/EIO when the last slave holder
  goes). A spawn error replies `error` `spawn failed` (the error text is not sent).
- **Fork lock (macOS):** std on macOS accepts and then sets `CLOEXEC` separately, so a connection accepted while a
  pane forks could leak into it. One process-wide `FORK_LOCK` mutex is held:
  - by the spawner around open-plus-spawn;
  - by the accept loop around each accept-plus-cloexec.
  The listener is set non-blocking in `listen.rs`, so the lock is never held across a blocking accept: the loop tries
  once per 50 ms. An accepted stream is set back to blocking.
- **Size:** rows and cols clamped to 1..=1000 on create and on resize; `Pty::resize` and the `vt100` screen size change
  together, under the pane mutex.
- **Pane cap:** at most 64 panes (live plus finished-not-yet-reported); `new_pane` past that replies `error`
  `too many panes`.
- **Screen:** one `vt100::Parser` per pane, scrollback `SCROLLBACK_LINES = 2000` (a Rust const; A2 wires the setting,
  hard cap 10000).
- **Draining:** one reader thread per pane reads the master (blocking, via `&Pty`) and feeds the parser under the pane
  mutex. It never touches a client. It stops on EOF/EIO, or 200 ms after the lifecycle thread marks the child reaped
  (a background job holding the slave cannot keep a pane open), then drops its handle.
- **Input:** each pane has an input writer thread fed by a bounded channel of 16 chunks (each ≤ 65536 bytes).
  - The connection thread only `try_send`s. On a full channel the chunk is dropped and one stderr line
    `t-rex serve: pane input dropped (pane not reading)` is written once per stall (reset when a send next succeeds).
  - The writer does a blocking `write_all` through `&Pty`; it ends on EIO when the pane dies.
  - Input bytes are never logged or stored beyond the channel.
- **Lifecycle (one reaper):** the lifecycle thread owns every `std::process::Child`. On the SIGCHLD flag, and every
  50 ms, it calls `Child::try_wait()` per unreaped pane; never `waitpid(-1)`.
  - A reaped child's status is stored on the pane; `pane_exited` is queued for the attached client.
  - `killpg` is only ever sent to a child not yet reaped (no pid reuse).
  - `close_pane`: `SIGHUP` to the pane's process group, then `SIGKILL` if still unreaped after 2 s.
- **Finished panes:** a finished pane keeps its id and status until a `pane_exited` for it has been written to a client.
  - It shows in `list` as `alive: false` with `status`. `input`/`resize`/`snapshot` to it reply `error` `pane exited`.
  - On attach, the server pushes `pane_exited` for each finished, unreported pane.
  - Pane ids are u32, never reused while the server lives.
- **Locking:** lock order is the pane map, then one pane. No pane mutex is held across a PTY write, a client write or a
  channel send. The snapshot encoder copies what it needs under the pane mutex, then encodes outside it.

### 3. Protocol after the handshake (`docs/ui-protocol.md`, `src/server/session.rs`)

Still protocol version 1 (unreleased); `docs/ui-protocol.md` gains the table below. Every frame is one JSON object with
a string `t`. Byte payloads are JSON arrays of integers 0..=255. Unknown fields are ignored.

| Direction | `t` | Fields | Reply / effect |
|---|---|---|---|
| client → server | `new_pane` | `rows`, `cols`; optional `env` (list of `[name, value]`), `cwd` | `pane_created` `{pane}` |
| client → server | `input` | `pane`, `data` (bytes, ≤ 65536) | none (queued to the pane) |
| client → server | `resize` | `pane`, `rows`, `cols` | none (clamped) |
| client → server | `close_pane` | `pane` | none; `pane_exited` follows |
| client → server | `snapshot` | `pane` | one or more `screen` frames |
| client → server | `list` | — | `panes` `{panes: [{pane, rows, cols, alive, status?}]}` |
| client → server | `detach` | — | the server closes the connection; panes keep running |
| server → client | `screen` | `pane`, `part` (0..), `last` (bool), `rows` `[{y, cells}]`, `cursor` `[row, col]`, `cursor_visible`, `modes` | full screen, split by rows |
| server → client | `pane_exited` | `pane`, `status` (`{"code":n}` or `{"signal":n}`) | pushed |
| server → client | `error` | `msg` (fixed string), optional `re` (the request's `t` if it was a known one), optional `pane` | — |
| server → client | `bye` | — | pushed; the server is exiting |

- **Errors:** fixed strings only, never echoing client or pane data: `unknown message`, `malformed message`, `unknown
  pane`, `pane exited`, `input too large`, `too many panes`, `no usable shell`, `spawn failed`, `another client is
  attached`. Each error leaves the connection open, except `another client is attached` and a frame over `MAX_FRAME`
  (A1a), which close it.
- **Cells:** a cell is `[text, width, attrs]`. Rows, columns and `cursor` are 0-based.
  - `text` is the cell's `vt100` contents: empty for a blank cell, which has width 1.
  - `width` is 1, or 2 for a wide character; 0 marks the trailing half of a wide character (text empty).
  - `attrs` holds only the non-default keys among `fg`, `bg` (`0..=255` or `"#rrggbb"`), `bold`, `dim`, `italic`,
    `underline`, `inverse`.
  - Cell text is passed through as data, not yet sanitised for display (B1 adds `clean_cell` before A2 draws it).
- **Modes:** `modes` is `{application_cursor, application_keypad, bracketed_paste, mouse_mode, mouse_encoding}` from
  the `vt100` screen (`screen.rs:689-719`), so A2 can encode keys, paste and mouse.
- **Splitting:** a snapshot is encoded by streaming into a byte buffer (no `serde_json::Value` tree), adding whole rows
  until the next row would take the frame past `MAX_FRAME - 64 KiB`. Then that frame is sent and the next part starts.
  - Every part carries `cursor`, `cursor_visible` and `modes`; only the final part has `last: true`.
  - A client renders the snapshot only when it has every part through `last`.
  - The worst-case row fits one frame: 1000 cells × (22-byte `vt100` contents + truecolour `fg` and `bg` + every
    flag) is about 130 KB.
- **One client:** while a client is attached, a second connection that completes the handshake gets `error`
  `another client is attached` (written with a 2 s write timeout) and is closed; the first is untouched.

### 4. Writing to the client (`src/server/listen.rs`, `src/server/session.rs`)

- `listen.rs` hands an accepted, verified, handshaken stream to the session:
  - It sets a write timeout on it first: 5 s, or `T_REX_SERVE_WRITE_TIMEOUT_MS` (integer 100..=5000; any other value
    is ignored and 5000 is used).
  - It then passes a read half, a write half (`try_clone`) and a closer, `Box<dyn Fn() + Send + Sync>`, that calls
    `shutdown(Both)`. `session.rs` never names a socket type.
- Each attachment has one writer thread fed by a bounded channel of 16 frames (each ≤ `MAX_FRAME`, so at most 16 MiB
  queued). Producers:
  - The connection thread (replies, snapshot parts) uses a blocking `send`: it waits only on its own client.
  - The lifecycle thread (`pane_exited`) uses only `try_send`; on a full channel the record stays unreported on the pane
    and is pushed on the next attach.
  - The orderly exit (`bye`) uses `try_send`, then waits at most 500 ms.
  - Nothing on the pane side, and nothing in the lifecycle thread, ever waits for the client.
- **Ending an attachment:** any of the following calls the closer once, which wakes the connection thread's blocked
  `read_frame`:
  - a writer that hits the write timeout or a write error;
  - `detach`;
  - a client EOF or read error.

  The attachment slot is released **before** the connection is closed, so a client may reconnect at once. Panes keep
  running and keep being drained.

## Files

| File | Change |
|---|---|
| `Cargo.toml`, `Cargo.lock` | pins above |
| `src/main.rs` | `serve` dispatched before config load; exit codes |
| `src/lib.rs` | only if a new top-level module is needed (`pub mod server;` already exists) |
| `src/server/mod.rs` | module list |
| `src/server/daemon.rs` | new: start-up order, `setsid`, signals, lifetime, orderly exit, exit codes |
| `src/server/pty.rs` | new: shell and cwd resolution, env, spawner thread, fork lock, size clamp (the only server file allowed `Command`) |
| `src/server/session.rs` | new: panes, parsers, reader/input/lifecycle threads, protocol, snapshot encoder, writer channel, one-client rule |
| `src/server/listen.rs` | non-blocking accept under the fork lock; write timeout; hand-off of read half, write half and closer; `remove_socket`; every A1a check kept; `serve_handshakes` kept for `tests/wire.rs` |
| `tests/static_scan.rs` | `Command` allowed in `server/pty.rs`; no print macros under `src/server/`; two scan unit tests |
| `tests/pane.rs` | new, headless (below) |
| `tests/fixtures/` | new: small `#!/bin/sh` and `#!/usr/bin/perl` pane programs (copied to the test temp dir at mode 0700) |
| `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | message table; `t-rex serve` noted as internal; changelog entry |

## Tests (`tests/pane.rs` unless noted; Linux and macOS CI)

**Harness:**
- Every test runs the real binary (`env!("CARGO_BIN_EXE_t-rex")`) with `T_REX_RUNTIME_DIR` set to a temp dir that it
  first asserts is under the test's temp root.
- The server's stdout and stderr go to files in that dir.
- The test client is built on A1a's `client::connect` + `wire`.
- Pane programs are fixture scripts copied into the temp dir at mode 0700, whose absolute path is passed as `SHELL` in
  the pane `env`. Never `perl -e` in `SHELL`.
- `T_REX_SERVE_IDLE_SECS` is left at its default except in `server_exits_when_idle_without_panes`.
- Every server is stopped in a guard: `SIGTERM`, wait 4 s (longer than the 2 s escalation), then `SIGKILL`.
- RSS is read from `/proc/<pid>/status` (`VmRSS`) on Linux and `/bin/ps -o rss= -p <pid>` on macOS.
- Producer volumes are 2 MiB: a PTY buffer is under 64 KiB, so this proves draining.
- Input sent to a stalled pane contains a newline every 64 bytes: in canonical mode without newlines, Linux discards
  overflow instead of blocking.
- Where a test asserts a pane's final output, the fixture pauses 200 ms before exiting.

New tests, by name:

1. `pane_echoes_input` — `SHELL` = a `cat` fixture; input a unique sentinel plus `\r`; a `snapshot` shows it; the
   sentinel never appears in the server's stdout or stderr files.
2. `pane_survives_detach_and_reattach` — echo text, `detach`, reconnect at once (not refused), `snapshot` shows the
   text; the pane pid is alive.
3. `output_drained_while_detached` — a keeper `cat` pane plus a producer that writes 2 MiB, a marker, pauses, exits 0.
   - The client detaches; the producer's pid is gone within 20 s.
   - A new client receives a pushed `pane_exited` code 0 for it; after that, `list` no longer shows it.
4. `stalled_pane_input_does_not_block_others` — a fixture that never reads stdin gets 2 MiB of input in 32 frames.
   - Then a `list` round trip completes within 1 s, and a second `cat` pane echoes within 2 s.
   - The input sentinel is never in the server's stdout or stderr; the "input dropped" line appears exactly once.
5. `stalled_client_does_not_stall_reaping` — default write timeout; a 1000×1000 pane; the client sends 100 `snapshot`
   requests and stops reading. A second pane, a fixture that exits 3 after 1 s, is reaped while the client is still
   stalled:
   - `kill(pid, 0)` returns `ESRCH` within 3 s;
   - server RSS stays under 200 MB for 4 s.
6. `stalled_client_evicted_and_new_client_attaches` — `T_REX_SERVE_WRITE_TIMEOUT_MS=300`; the client floods `snapshot`
   requests without reading. Within 5 s:
   - a new client completes the handshake and gets `panes`, not `another client is attached`;
   - the pane is alive.
7. `snapshot_frames_never_exceed_max_frame` — a 1000×1000 pane filled with wide characters, then refilled with
   truecolour fg/bg plus every flag:
   - every `screen` frame is ≤ `MAX_FRAME`;
   - `part` counts up from 0, only the final part is `last: true`, and the parts' rows cover `y` 0..999 once each.
8. `osc_buffer_capped_at_1024` — unit test (`session.rs` `#[cfg(test)]`) with a `vt100::Parser` built as in
   `Cargo.toml`: a 10 MiB OSC reaches `unhandled_osc` with its parameter ≤ 1024 bytes, and text after it renders.
9. `scrollback_capped` — unit test of the pane parser constructor: 20000 lines in, scrollback holds 2000.
10. `resize_clamped` — a `#!/bin/sh` fixture prints `stty size` on start and after each `SIGWINCH`. Rows and cols of 0
    and 5000 become 1 and 1000, in `list` and in the printed size.
11. `child_sees_only_fds_0_to_2` — a perl fixture stats `/dev/fd/N` for N in 0..=255 (as the crate proof did): only 0,
    1 and 2 exist (no directory handle).
12. `child_signal_mask_empty_sigpipe_and_sighup_default` — a perl fixture reports:
    - an empty blocked set (`sigprocmask`);
    - `SIGPIPE` and `SIGHUP` at their default dispositions.
13. `server_runs_in_own_session` — the server is started normally; a `list` round trip completes first.
    - Then `getsid(server) == server pid`.
    - After `SIGHUP` it still serves, and its pane is alive.
14. `serve_as_group_leader_keeps_group_and_says_so` — started with `process_group(0)`: the stderr line above, and it
    serves a pane.
15. `sighup_with_closed_stderr_keeps_serving` — started with stderr a pipe whose read end is closed; after `SIGHUP`, a
    `list` round trip and a pane echo still work.
16. `server_exits_after_last_pane_closes` — `close_pane` on the only pane: exit code 0; the socket is gone.
17. `server_exits_when_idle_without_panes` — `T_REX_SERVE_IDLE_SECS=1`, no pane: exits 0 within 5 s; the socket is gone.
18. `exited_pane_reaped_while_server_runs` — two `cat` panes; `close_pane` one. While the server is still running,
    `kill(pid, 0)` returns `ESRCH` within 3 s (a zombie would still answer).
19. `close_pane_escalates_to_sigkill` — a fixture that ignores `SIGHUP`; `close_pane`; within 4 s the pid is gone and
    `pane_exited` has `signal` 9.
20. `sigterm_hangs_up_panes_and_cleans_up` — a `cat` pane plus a `SIGHUP`-ignoring pane, client attached; `SIGTERM`:
    - both pids are gone;
    - the client received `pane_exited` for both, then `bye`;
    - the socket is gone; exit code 0.
21. `second_client_refused` — the second connection gets the error and is closed; the first still works.
22. `pane_env_fixed_and_scrubbed` — the server is started with `TREX_SERVER_CANARY=1` in its own environment. The pane
    `env` holds `T_REX_RUNTIME_DIR=x`, `T_REX_FOO=y`, `TERM=dumb`, `KEEP=1`, a bad name, and a value with a NUL. The
    child sees:
    - `TERM=xterm-256color`, `T_REX_PANE=<id>` and `KEEP=1`;
    - no other `T_REX_*` name, no `TREX_SERVER_CANARY`, and neither dropped pair.
23. `shell_resolution_order` — unit test of the resolver with injected env and passwd:
    - an absolute executable `SHELL` is used, including through a symlink;
    - a relative, missing, non-executable, directory or NUL `SHELL` falls back to the passwd shell;
    - with both bad: `no usable shell` and no spawn.
24. `cwd_resolution_falls_back` — unit test: a valid `cwd` is used; a relative, missing or NUL `cwd` falls back to the
    passwd home; a missing home falls back to `/`.
25. `unknown_and_malformed_messages_answered_not_fatal` — unknown `t`, bad JSON, missing field, unknown pane, oversized
    `input`. Each gets its fixed error, with `re` where known; none echoes the payload sentinel; the connection still
    works.
26. `pane_count_capped` — 64 `cat` panes are created; the 65th gets `too many panes`.
27. `no_agent_no_settings_works` — `HOME` and the config dirs empty, plus a broken config file at the default path:
    serve, create a pane, echo works.
28. `server_has_no_print_macros` and `command_allowed_only_in_source_and_pty` — `tests/static_scan.rs` unit tests: the
    scan passes on the tree, and fails on a synthetic `server/session.rs` holding `eprintln!` or `Command`.

Existing tests unchanged and green, including `tests/static_scan.rs`, `tests/socket.rs`, `tests/wire.rs`,
`tests/init.rs`.

Gates (both OSes, the CI matrix from A1a): `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` (as CI runs
it), `cargo test --locked`, `cargo deny check`.

## What NOT to do

- No `unsafe`, no `pre_exec`, no `fork`, no `waitpid(-1)`, no `SIG_IGN`. No new crate beyond the four pins; no
  `tokio`, no async, no `O_NONBLOCK` on a PTY.
- No raw pane bytes to a client, ever; no logging of input, output or cell text (stderr carries the fixed lines in this
  spec only); no print macros under `src/server/`.
- No pushed `rows` updates, no coalescing or diffing (A1b-2). No query replies, OSC 52/7501, title, `clean_cell`,
  settings file, prefix key, `t-rex attach` or UI.
- No signal blocked in any thread; panes spawned only from the spawner thread; no pane mutex held across a PTY write,
  a client write or a channel send.
- Do not change A1a's runtime-dir, lock, peer or handshake checks, or the usage text. Do not add a `Drop` unlink to
  `Listener`.
- Do not commit; leave changes in the working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child). Readers:
  - `src/wire.rs` (framing only, unchanged);
  - `src/client/connect.rs` (unchanged);
  - `tests/wire.rs` (unchanged);
  - A1b-2 and the A2 client (future).
- `src/server/listen.rs`:
  - `serve_handshakes` (`:125`; its callers are `tests/wire.rs` `handshake_succeeds` (`:57`) and
    `silent_peer_does_not_stall_others` (`:87`)) stays as is for those tests.
  - The session hand-off is a new function used only by `daemon.rs`.
  - `accept`/`accept_expecting` (`:97`, `:107`) keep their checks; the non-blocking accept is a new function.
- `src/main.rs` `args()` (`:31`) and the usage line (`:174`): reader `tests/init.rs` `init_usage_errors` (`:276`,
  unchanged). `serve` returns before `load` (`:182`).
- Environment names `T_REX_SERVE_IDLE_SECS`, `T_REX_SERVE_WRITE_TIMEOUT_MS` (read by `daemon.rs`/`listen.rs` only),
  `T_REX_PANE` (set in panes; A2 reads it to refuse nesting). `T_REX_RUNTIME_DIR` (A1a, unchanged) is scrubbed from
  panes.
- Exit codes of `t-rex serve` (0, 1, 3): reader A2's launcher (future).

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex serve owns panes that are real PTYs running the resolved shell; input reaches the pane; a snapshot returns the screen as cell data split into frames under MAX_FRAME; a pane survives detach and immediate reattach with its process alive.
  - id: M2
    text: Pane output is drained with no client attached and while a client stalls; finished panes are reaped by one reaper while the server runs, kept until reported, and reported to a client that attaches later.
  - id: M3
    text: The server runs in its own session when not a group leader, survives SIGHUP even with a closed stderr, exits after its last live pane is gone or when idle, and on SIGTERM hangs up, escalates to SIGKILL, reaps every pane, reports them, sends bye and removes its socket; close_pane escalates the same way.
  - id: M4
    text: Pane children see only fds 0-2, an empty blocked-signal mask, default SIGPIPE and SIGHUP, an environment built only from the client's filtered list with TERM=xterm-256color and T_REX_PANE set; sizes are clamped to 1..=1000; at most 64 panes.
must_not:
  - id: N1
    text: A pane that does not read its input, or a client that does not read its replies, blocks another pane, the connection's other requests, reaping, or a new client attaching, or grows server memory past 200 MB.   # mutants: write input to the PTY on the connection thread; lifecycle thread uses a blocking send for pane_exited; unbounded writer channel; release the attach slot only after the read thread exits
  - id: N2
    text: A frame exceeds MAX_FRAME, or input bytes, pane bytes or cell text reach stderr, stdout, a log or an error message.   # mutants: send the whole snapshot in one frame; write the input bytes to stderr with writeln; echo the request payload in error msg
  - id: N3
    text: An OSC buffers more than 1024 bytes (vt100 default features on).   # mutant: drop default-features = false
  - id: N4
    text: A pane child inherits a blocked signal, an ignored SIGHUP, a non-standard fd or the server's environment, or a second client attaches while one is attached.   # mutants: block SIGUSR1 in the spawner thread; set SIGHUP to SIG_IGN instead of a flag; clear CLOEXEC on the listener fd; omit env_clear; accept a second client
  - id: N5
    text: Server exit or close_pane leaves a pane process group member alive, a zombie while the server runs, or the socket behind.   # mutants: skip the SIGKILL escalation; skip reaping; skip socket removal
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    intent: "On my Mac, Claude runs all of t-rex's tests and checks: each of the 29 new tests passes, and each sabotaged copy of the server (one per must-not rule) is caught by its test, so a pane that stops reading, a client that stops reading, a stray signal setting or a leaked file can't hang or leak through unnoticed."
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    intent: "The same tests pass on Linux too, in GitHub CI on Ubuntu and macOS, so the server behaves the same on both systems before the UI is built on it."
interface:
  - t-rex serve (internal; usage text unchanged; exit codes 0, 1, 3)
  - docs/ui-protocol.md v1 messages new_pane, input, resize, close_pane, snapshot, list, detach, pane_created, panes, screen, pane_exited, error, bye
  - env T_REX_SERVE_IDLE_SECS (1..=30), T_REX_SERVE_WRITE_TIMEOUT_MS (100..=5000), T_REX_PANE (set in panes)
```

Pre-fix note: new code, so the named tests are red before the change. Each must_not's mutants (in the comments above)
are its red check, each caught by its named test and not by an earlier failure: N1 by tests 4, 5 and 6; N2 by 7, 1, 4
and 25; N3 by 8; N4 by 12, 11, 22 and 21; N5 by 19 and 20, 18, and 16 and 17.

## Review findings folded in (rev 1 → rev 2)

| Finding | Where |
|---|---|
| PTY write timeout impossible; head-of-line input (Fable B1, Neon B1) | §2 Input: per-pane writer thread, `try_send`; test 4 |
| Snapshot vs queue cap; split-frame semantics (Fable B2, Neon B2) | pushed updates moved to A1b-2; §3 Splitting: `part`/`last`, streaming encoder; test 7 |
| Ending an attachment needs `shutdown` (Fable B3, Neon S1) | §4 closer; slot released first; tests 2 and 6 |
| Two reapers; EOF-only finish; no close escalation; detached test contradiction (Fable B4, Neon B4/B5) | §2 Lifecycle and Finished panes; tests 3, 18 and 19 |
| Uncaught mutants: skip reaping, skip killpg, blocking send, input timeout, fd, env_clear (Fable B5, Neon B5/B7) | must_not mutant list rewritten; tests 1, 4, 5, 18, 19, 20 and 22 |
| `perl -e` as `SHELL`; `/dev/fd` directory handle (Fable S1/S2, Neon B6) | Harness; test 11 |
| `eprintln!` panics on a closed stderr; mutex poisoning (Fable S3) | §1; static scan rule; test 15 |
| No pane cap (Fable S4, Neon S2) | §2 Pane cap; test 26 |
| `setsid` race (Fable S5) | §1 start-up order; test 13 |
| Timing: idle secs, writer timeout, volumes, RSS, `ps`, ioctl constants (Fable S6, Neon S7/N3) | Harness; `T_REX_SERVE_WRITE_TIMEOUT_MS`; test 10 uses `stty size` |
| macOS accept-then-cloexec race (Fable S7) | §2 Fork lock |
| Protocol gaps: `modes`, `dim`, error `re`/`pane`, attach semantics, cell encoding, 0-based (Fable S8, Neon S3) | §3 |
| NUL in env/cwd/`SHELL`; home undefined; exit codes; `serve` before config load (Fable S9, Neon S6) | §1, §2; tests 22, 23, 24 and 27 |
| Scope too big for one run (Fable S10) | this split |
| Combining-mark row size (Neon S4) | `vt100` caps cell contents at 22 bytes (`cell.rs:4`); worst-case row tested (test 7) |
| `SIGHUP` must not be `SIG_IGN`; `bye` flush; `killpg` pid reuse (Neon S5) | §1 Signals and Orderly exit; §2 Lifecycle |
| Static scan `Command` substring; `listen.rs` socket removal; scrollback const; CI clippy flags; second-client write timeout (Fable and Neon nits) | §Pins; §1 step 5; §2 Screen; Gates; §3 One client |

## Appendix B — parent plan excerpts (verbatim)

## Design rules carried from v0.0.1 (operator, 2026-12-10)

1. t-rex owns its interfaces; its code never names k3d-manager, an agent product or a host.
2. t-rex works fully with **no agent configured**. Panes are useful on their own; a missing or broken setting never
   stops t-rex starting or blanks a pane (degrade, do not refuse). Every child has a no-agent test.
3. Agents get **default-deny** tools; the user grants by policy; enforcement sits at a real boundary, never only a
   text filter. (No agent feature ships in v0.0.2; see "Moved to v0.0.3".)
4. A password prompt is **human-only**, decided from terminal state, never from prompt text.

## Threat model (first interactive release)

| Asset / power | Threat | Control (each gets a test and a named mutant) |
|---|---|---|
| Pane shells (full user power) | another local user attaches | server: runtime dir `$XDG_RUNTIME_DIR/t-rex/` or `$TMPDIR/t-rex-$UID/` (empty or relative values ignored; fallback `/tmp/t-rex-$UID/`; override `T_REX_RUNTIME_DIR` for tests and long `TMPDIR`) checked by lstat: a directory, no symlink, owned, mode masked with `0o077` == 0 (not the `0o022` mask `config.rs` uses), refused otherwise; socket bound under umask 077 with the previous umask restored right after `bind()` and before any pane spawns (else every pane shell inherits 077); socket 0600 and checked `is_socket()`; peer uid (`getpeereid` / `SO_PEERCRED`) on every accepted connection |
| The user's keystrokes | client connects to an impostor server (Fable B7: another user pre-creates `/tmp/t-rex-$UID/` on Linux without `XDG_RUNTIME_DIR`) | **client** applies the same directory checks and checks the server's peer uid before sending a byte; the server holds a lifetime non-blocking exclusive `flock` on a sibling lock file (`O_NOFOLLOW|O_CLOEXEC`) and only then unlinks a confirmed-stale socket and binds (never an unlocked unlink-then-bind); socket path checked against `sun_path` (103 bytes + NUL on macOS, 107 + NUL on Linux): too long fails closed with a message naming `T_REX_RUNTIME_DIR` |
| The user's real terminal | hostile pane output (escapes, OSC 52, title, queries, colours outside the pane) | each pane's bytes go only into that pane's server-side grid; the client draws cells, never forwards raw bytes; cells cross the UI protocol as data (char, width, attributes), and the client draws them with its own small Ratatui widget (no `tui-term`, decision 2); a new `sanitize::clean_cell` (not `clean`, which collapses whitespace and truncates by char count) drops control and bidi characters, caps combining marks per cell, and clips by display width (`unicode-width`) so wide/combining characters cannot paint outside the pane; title set dropped |
| Query replies (Fable B4) | dropped replies stall shells/vim; answered replies inject attacker-chosen bytes | the pane's emulator answers a fixed allowlist from its own state, into that pane's PTY only: DA1 (`CSI c`), DSR 5 and 6 (`CSI 5n`, `CSI 6n`); never answers title report (`CSI 21 t`), DECRQSS, OSC colour queries, XTGETTCAP or ENQ; never forwards any query to the outer terminal; queries are intercepted in-stream so DSR 6 reports the cursor position at the query's place in the byte stream (`hello ESC[6n world` in one read); replies are written non-blocking with a small per-pane bound, dropped (and rate-limited) when the PTY input is full, so a pane flooding queries without reading cannot block or grow the server (query-flood test in B1) |
| Pane status (OSC 7501) | spoofing, flooding | parsed, length-capped, rate-limited, text through `sanitize.rs`; a pane's OSC 7501 updates only its own pane item (never another pane or a `t-rex/v1` source item) and feeds only `t-rex attach`'s `prefix i` view, never plain `t-rex`; a state t-rex raises itself (`secret` → `blocked`/`auth`) cannot be overridden by the pane's own OSC 7501 |
| Secrets typed at a prompt | shown or logged | in `secret` state: masked dots (count only); human keystrokes are never logged in any state |
| The user's clipboard | a pane reads it, or overwrites it (paste-jacking) | OSC 52 **read** never honoured; OSC 52 **write** from a pane **off by default** (decision 1d); the settings file holds the default and a per-pane toggle (`prefix c`) turns it on for that pane until it closes; border notice; size cap; strict base64 decode (reject whitespace, `?`, non-alphabet, over-cap), target normalised to `c`, **re-encoded** canonically by t-rex before it reaches the outer terminal; writes arriving while detached are dropped, never queued; t-rex's own copy mode is the normal path |
| Paste (Fable S2, Neon B5) | pasted text containing an end marker ends the bracket and runs (including nested `ESC[ESC[201~201~` and C1 `0x9b 201~` / `U+009B 201~`) | every `0x1b`, `0x9b` and `U+009B` is removed from a pasted payload before wrapping (no marker can survive any number of passes); tests: nested marker, C1 forms, positive control of a normal wrapped paste; with bracketed paste off in the pane, a multi-line paste is delivered as-is (documented) |
| Child processes (Fable S1) | inherited fds, signal state, tokens | `CLOEXEC` on every master fd, listener, lock file and log fd (test: a pane child sees only fds 0-2); signal dispositions and mask reset (Rust leaves `SIGPIPE` ignored); pane env from the attaching client plus `TERM` (one fixed value) and a nesting marker; `t-rex attach` refuses to nest |
| Server process | dies with the window, leaks, starves | `t-rex attach` spawns `t-rex serve` without `process_group(0)` and with stdio on `/dev/null`, so its `setsid` succeeds (a process-group leader gets `EPERM`); a direct `t-rex serve` that gets `EPERM` keeps its group and says so; no controlling tty, survives `SIGHUP` when the terminal window closes; reaps children; hangs up panes on exit; keeps draining PTYs while detached or while the client is slow, with bounded client queues |
| Memory | unbounded growth from a pane | caps (numbers in the child specs): scrollback lines × panes, OSC/DCS/APC string length, pane count; resize clamped (rows/cols 1..=1000) |
| UI protocol | old/new binary mismatch, oversized frames, a hung peer | framed; frame length checked against the cap before allocating; version handshake with a timeout, handled per connection so a hung same-uid connection cannot stall PTY draining; a clear error in both directions (older client vs newer server and the reverse); documented in `docs/ui-protocol.md` like `source-protocol.md` |
| Settings file (Neon B7) | tampered or malformed settings weaken a control | loaded with the `config.rs` pattern (lstat, open, fstat, `(dev, ino)`, owned, not group/world-writable, no symlink on file or dir); unsafe or malformed → secure defaults (`clipboard_write` off, `mask_secret_input` on, default prefix) with a status warning, never a refusal to start |
| The user's terminal after a crash | left in raw mode | client panic hook and `SIGTERM`/`SIGHUP`/`SIGINT` handling restore raw mode, alternate screen, mouse capture and bracketed paste (keyboard enhancement flags too, if ever pushed). `SIGKILL` cannot be caught: after `kill -9` the shells and server survive, `reset` restores the terminal, and `t-rex attach` reattaches |

Out of scope here: agent input (v0.0.3), SSH (v0.0.3), network listeners of any kind (none in v0.0.2), Claude Code
hooks (v0.0.4). One attached client at a time in v0.0.2 (a second attach is refused with a message).

- **Crate proof result (Claude, 2026-12-11; evidence `docs/assets/2026-12-11-t-rex-a1a-crate-proof.txt`, m4 macOS
  Darwin 25.5.0 and Linux `rust:1-slim` on OrbStack kernel 7.2.12, toolchain 1.100.1, crate under
  `#![forbid(unsafe_code)]`, `cargo deny` with t-rex's `deny.toml` green, no `tokio`/`socket2`, 44 crates):**
  chosen pins `vt100 =0.18.1` **with `default-features = false`**, `pty-process =0.5.4` (no `async` feature),
  `nix =0.32.0` (features `term`, `socket`, `process`, `fs`, `user`, `signal`, `ioctl`), `signal-hook =0.4.6`,
  `unicode-width =0.2.3`. Proved on both OSes:
  - `vt100` `Callbacks`: `CSI 6n` reaches `unhandled_csi` with the live `Screen`, cursor at the query's place
    (`hello ESC[6n world` → `(0,5)`); `CSI c`, `0c`, `5n`, `21t` reach it too (vt100 answers nothing); OSC 52 write →
    `copy_to_clipboard`, OSC 52 query → `paste_from_clipboard`, OSC 7501 → `unhandled_osc`, title → `set_window_title`;
    bracketed-paste, application-cursor and mouse-mode state readable; cells readable for serialisation.
  - **Finding 1:** `vt100`'s default `std` feature turns on `vte/std`, which buffers an OSC **without limit** (a 10 MiB
    OSC arrived whole). With `default-features = false` the OSC is capped at 1024 bytes and every other check still
    passes. A1b pins it that way and carries the 10 MiB OSC test as a guard (a dependency turning `std` back on goes
    red). Consequence: a pane's OSC 52 write is limited to about 760 bytes of text (1024 base64 bytes less the
    prefix); fine for the off-by-default pane path, while t-rex's own copy mode has no such limit. DCS, APC, PM and SOS
    strings of 10 MiB are consumed without buffering and text after them renders.
  - `pty-process`: child is a session leader with a controlling tty (`setsid` + `TIOCSCTTY` in the crate's own
    `pre_exec`); master fd `CLOEXEC`; child sees only fds 0-2; `tcgetattr` on the master works; SIGPIPE is default in a
    non-Rust child (std `Command` resets it).
  - **Finding 2:** the child **inherits the spawning thread's blocked-signal mask** (neither std nor `pty-process`
    resets it, and we cannot use `pre_exec`). Control: spawning from a thread with an empty mask gives the child an
    empty mask. Rule for A1b: panes are spawned from a thread that never blocks signals (signal handling uses
    `signal-hook` flags, which install handlers and block nothing), and a test asserts a non-Rust child's mask is
    empty.
  - Sockets: umask 077 around `bind()` then restored (socket `0700`, `is_socket`); peer uid via `getpeereid` (macOS)
    and `SO_PEERCRED` (Linux) on both the accepted and the connected fd; `flock` exclusive non-blocking (second holder
    gets `EAGAIN`), lock fd `CLOEXEC`, `O_NOFOLLOW` refuses a symlinked lock file; `sun_path` limit 103 bytes on macOS,
    107 on Linux (std error "path must be shorter than SUN_LEN"); `setsid` succeeds when spawned without
    `process_group(0)` and gets `EPERM` with it; `getpwuid` shell; SIGTERM/SIGHUP via `signal-hook` flags with no
    `unsafe`; `unicode-width` gives wide 2, combining 0.
