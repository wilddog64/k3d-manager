# Review brief — t-rex v0.0.2 child A1b PTY server spec (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewers:** Neon (`gemini-4-neon-high`) and Fable, each blind: judge the spec on its own and against the t-rex code,
not against any other review's verdict
**Intent approved:** operator, 2026-12-11
Approval given in session ("so can you write up A1b spec and have fable/neon reviewed then send me intent?").
**Spec:** [`t-rex-v0.0.2-child-a1b-pty-server.md`](t-rex-v0.0.2-child-a1b-pty-server.md)

**Intent:** Independent reviewers confirm the PTY server design is safe and buildable in one worker run before intents
are written: panes cannot block each other or the server, a slow client cannot grow memory, children start clean (fds,
signals, environment), the server survives its terminal and cleans up after itself, and every control has a test and a
mutant that a test catches.

## Task

Review the spec (Appendix A) read-only against `wilddog64/t-rex` branch `v0.0.2` (head `361b1b1`): `src/main.rs`,
`src/server/listen.rs`, `src/wire.rs`, `src/runtime.rs`, `src/client/connect.rs`, `Cargo.toml`, `deny.toml`,
`tests/static_scan.rs`, `tests/wire.rs`, `tests/init.rs`, `docs/ui-protocol.md`, and the parent plan excerpts
(Appendix B). Report BLOCKING / SHOULD / NIT findings with the spec section or file:line, and a verdict:
READY TO DISPATCH / READY WITH FIXES / NOT READY.

Check:
- **Concurrency:** reader threads, per-pane mutex, the coalescing sender, the bounded queue and `needs_full`; deadlocks,
  lost updates, a pane that floods while the client is slow; input writes with a timeout on a blocking PTY fd.
- **Process hygiene:** `setsid` after bind, `EPERM` path, signal flags only and no blocked signals (crate finding 2),
  `CLOEXEC`, reaping (SIGCHLD, zombies), `killpg` on exit, the idle window, orphaned servers in tests.
- **Protocol:** message table completeness for A2, error behaviour, frame splitting under `MAX_FRAME`, cell encoding
  (wide characters, combining marks, colours), byte arrays as JSON integers.
- **Environment and shell:** env filtering, `TERM`, `T_REX_PANE`, shell resolution, `cwd`.
- **Gates:** static scan (`Command` in `server/pty.rs`, socket types confined to `SOCKET_FILES`), `deny.toml`, pins, the
  `vt100` default-features guard.
- **Tests and mutants:** each must_not has mutants caught by its named test and not by an earlier failure; timing-based
  tests flaky on CI; tests that could leak processes or touch the real HOME.
- **Scope:** fits one worker run; nothing outside the Files table must change; nothing from A2/B1/C leaked in.

## Files

| File | Use |
|---|---|
| Appendix A below (verbatim copy of `docs/plans/t-rex-v0.0.2-child-a1b-pty-server.md` in k3d-manager) | the spec under review |
| Appendix B below (parent plan excerpts) | design rules, threat model, crate proof |
| `src/server/listen.rs`, `src/main.rs`, `src/wire.rs`, `Cargo.toml`, `tests/static_scan.rs` | code it changes |
| `src/runtime.rs`, `src/client/connect.rs`, `deny.toml`, `tests/wire.rs`, `tests/init.rs`, `docs/ui-protocol.md` | code it relies on |

## What NOT to Do

- Read-only: do not edit any file, commit, or run anything that starts a server or touches the network.
- Report findings only; do not rewrite the spec.

## Appendix A — the spec under review (verbatim)

# t-rex v0.0.2 child A1b — PTY server (rev 1)

**Status:** DRAFT — rev 1, 2026-12-11 (Claude); blind reviews (Fable, Neon) next; intents after review
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children: A1b; threat model; crate proof result)
**Depends on:** A1a, VERIFIED (t-rex `fe5e489f` + `361b1b11`, branch `v0.0.2`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Approval:** operator 2026-12-11: "so can you write up A1b spec and have fable/neon reviewed then send me intent?"

## Goal

`t-rex serve` (internal; started by `t-rex attach` in A2, or by hand and by tests) owns the panes: each pane is a real
PTY running the user's shell, with a server-side `vt100` screen and a capped scrollback. The server speaks the A1a
protocol to **one** attached client at a time: the client can open a pane, send input, resize, close, ask for a full
screen, and detach; the server sends screen rows as cell data (never raw pane bytes). Pane output is always drained,
attached or not, and a slow or stalled client can never block a pane or grow the server without bound. The server runs
in its own session with no controlling terminal, so closing the terminal window does not kill it; it exits when its
last pane closes. Everything is tested headless with a test client. No UI, no prefix key, no copy mode (A2, B2), no
query replies or OSC 52/7501 handling (B1), no secret-state detection (C).

## Design rules this child must keep (parent, operator 2026-12-10)

1. t-rex code never names k3d-manager, an agent product or a host (static scan).
2. Works with no agent and no settings file; degrade, never refuse to start.
4. Password prompts are human-only (no code here reads prompt text; no keystroke is logged anywhere).

## Pins and gate changes (from the A1a crate proof, `docs/assets/2026-12-11-t-rex-a1a-crate-proof.txt`)

| Crate | Pin | Why |
|---|---|---|
| `pty-process` | `=0.5.4`, `default-features = false` (no `async`) | PTY + `setsid` + controlling tty in the crate, `CLOEXEC` master, child sees fds 0-2 only, `Pty::resize` |
| `vt100` | `=0.18.1`, **`default-features = false`** | server-side screen; without `std` its OSC buffer is capped at 1024 bytes (with `std` an OSC buffers without limit) |
| `signal-hook` | `=0.4.6` | SIGTERM/SIGHUP/SIGINT/SIGCHLD as flags; installs handlers and blocks nothing |
| `nix` | `=0.32.0`, features add `process`, `signal` (keep `socket`, `fs`, `user`) | `setsid`, `getsid`, `killpg`, `waitpid`, `getpwuid` |

- `deny.toml`: unchanged (no new ban exceptions; the proof shows no `tokio`/`socket2`). `cargo deny check` must stay green.
- `tests/static_scan.rs`: `Command` is allowed in `src/source.rs` and the new `src/server/pty.rs` only; no other change.
  `SOCKET_FILES` stays `server/listen.rs`, `client/connect.rs`, `wire.rs`: the new session code is generic over
  `Read + Write` and never names a socket type.
- `#![forbid(unsafe_code)]` stays in `main.rs` and `lib.rs`.

## Change

### 1. `t-rex serve` (`src/main.rs`, `src/server/daemon.rs`)

- `args()` gains `serve` as the first and only argument (`t-rex serve` with anything after it is a usage error). The
  usage text printed today stays byte-identical (`serve` is internal and undocumented there), so
  `tests/init.rs::init_usage_errors` passes untouched.
- Start-up order: resolve and check the runtime dir (A1a `runtime_dir()` + `ensure_dir`), take the lock and bind
  (A1a `listen()`), **then** `setsid()`. `setsid` success → no controlling terminal. `EPERM` (started as a process-group
  leader, e.g. directly from an interactive shell) → keep the group, print one line to stderr
  `t-rex serve: already a process-group leader; running without a new session` and continue. Any other failure → exit 1.
  stdin/stdout/stderr are whatever the starter gave (A2's launcher passes `/dev/null`); the server never reads stdin.
- Signals, via `signal-hook` flags only (no handler does work; no signal is ever blocked in any thread):
  `SIGTERM`, `SIGINT` → orderly exit; `SIGHUP` → ignored (logged once to stderr); `SIGCHLD` → wake the reaper.
- Lifetime: the server exits when its last pane closes, or when no pane has been created within the idle window after
  start (30 s; the environment variable `T_REX_SERVE_IDLE_SECS`, integer 1..=30, shortens it for tests; any other value
  is ignored). Orderly exit: send `SIGHUP` to each pane's process group (`killpg`), wait up to 2 s, then `SIGKILL` the
  groups still alive, reap every child, send `{"t":"bye"}` to an attached client, remove the socket, release the lock.

### 2. Panes (`src/server/pty.rs`, `src/server/session.rs`)

- **Shell:** `$SHELL` from the pane environment if it is absolute, a regular file and executable by the user; else the
  passwd entry's shell (`getpwuid`) under the same checks; else the pane is not created and the client gets
  `{"t":"error","msg":"no usable shell"}` (the server keeps running). Never a literal shell name, never `-c`.
  The shell is started with no arguments (interactive because its stdin is a tty).
- **Spawn:** `pty_process::blocking::open()` then `Command::new(shell).spawn(pts)` from **one dedicated spawner
  thread** that never blocks signals (crate proof finding 2: a child inherits the spawning thread's blocked mask). The
  child's working directory is the client's `cwd` if it is an absolute existing directory, else the user's home.
- **Environment:** exactly the `env` list the client sent in `new_pane` (name/value pairs, names matching
  `^[A-Za-z_][A-Za-z0-9_]*$`, at most 512 pairs and 64 KiB in total; anything else → that pair dropped), then
  overwritten: `TERM=xterm-256color`, `T_REX_PANE=<pane id>` (nesting marker; A2 refuses to nest when it is set),
  and every other `T_REX_*` name removed. Nothing from the server's own environment leaks in.
- **Size:** rows and cols clamped to 1..=1000 on create and on resize; resize sets the PTY size (`Pty::resize`) and the
  `vt100` screen size together.
- **Screen:** one `vt100::Parser` per pane with scrollback `T_REX_SCROLLBACK_LINES` from the default 2000 (hard cap
  10000; there is no settings file yet, so this is a constant; A2 wires the setting).
- **Draining:** one reader thread per pane reads the PTY master in a loop and feeds the parser under a per-pane mutex;
  it never writes to a client and never waits on one. EOF or `EIO` → the pane is finished: reap the child
  (`waitpid`), record the exit status, notify the client if attached, free the PTY.
- **Input:** `input` bytes are written to the pane's PTY master from the connection thread with a 1 s write timeout;
  a pane that does not read its input does not stall other panes (the write times out and the bytes are dropped with a
  one-line stderr note, never their content). Input bytes are never logged or stored.
- **Close:** `close_pane` sends `SIGHUP` to the pane's process group; the reader sees EOF and finishes it as above.

### 3. Protocol after the handshake (`docs/ui-protocol.md`, `src/server/session.rs`)

Still protocol version 1 (unreleased); `docs/ui-protocol.md` gains the message table below. Every frame is one JSON
object with a string `t`; unknown `t` → `{"t":"error","msg":"unknown message"}` and the connection stays open;
malformed JSON or a missing required field → error reply, connection stays open; a frame over `MAX_FRAME` closes it
(A1a). Byte payloads are JSON arrays of integers 0..=255 (no new dependency).

| Direction | `t` | Fields | Effect |
|---|---|---|---|
| client → server | `new_pane` | `rows`, `cols`, `env` (list of `[name, value]`), `cwd` | create a pane; reply `pane_created` with `pane` (u32, never reused while the server lives) |
| client → server | `input` | `pane`, `data` (bytes, ≤ 65536) | write to the pane's PTY |
| client → server | `resize` | `pane`, `rows`, `cols` | clamp, resize |
| client → server | `close_pane` | `pane` | hang up the pane |
| client → server | `snapshot` | `pane` | full screen of that pane |
| client → server | `list` | — | reply `panes` with `[{pane, rows, cols, alive}]` |
| client → server | `detach` | — | server closes the connection; panes keep running |
| server → client | `rows` | `pane`, `full` (bool), `rows`: `[{y, cells}]`, `cursor` `[row, col]`, `cursor_visible` | screen update |
| server → client | `pane_exited` | `pane`, `status` (`{"code":n}` or `{"signal":n}`) | pane finished |
| server → client | `error` | `msg` (fixed strings only, never pane content) | — |
| server → client | `bye` | — | server is exiting |

A cell is `[text, width, attrs]`: `text` the cell's contents from `vt100` (one character plus combining marks),
`width` 1 or 2 (`0` for the trailing half of a wide character, text empty), `attrs` an object with only the non-default
keys among `fg`, `bg` (`"default"`, `0..=255`, or `"#rrggbb"`), `bold`, `italic`, `underline`, `inverse`.
Cell text is passed through as data and is not yet sanitised for display (B1 adds `clean_cell` before A2 draws it).

**Updates:** after a pane's parser changes, the connection's sender coalesces for 16 ms, then sends the rows whose
content differs from what that client was last sent (per pane, per client, by row hash). A `rows` message never exceeds
`MAX_FRAME`: rows are split across several messages; a single row of a 1000-column pane always fits (tested).
Attaching, `snapshot`, and recovery from a dropped queue send `full: true` with every visible row.

**One client:** while a client is attached, a second connection that completes the handshake gets
`{"t":"error","msg":"another client is attached"}` and is closed; the first is untouched.

### 4. Slow and absent clients (`src/server/session.rs`)

- Each attached client has one bounded outbound queue (at most 64 messages **and** 4 MiB of encoded bytes) drained by
  its own writer thread with a 5 s write timeout. Producers (the per-pane update path) only `try_send`; when the queue
  is full they drop that update and mark the pane `needs_full`; when the queue has room again the next update for that
  pane is a `full: true` snapshot. Nothing on the pane side ever waits for the client.
- A writer that times out, or a client that disconnects, ends the attachment; the panes keep running and keep being
  drained. A later client gets `full: true` for every pane it asks about.

## Files

| File | Change |
|---|---|
| `Cargo.toml`, `Cargo.lock` | pins above |
| `src/main.rs` | `serve` subcommand |
| `src/lib.rs` | export new modules |
| `src/server/mod.rs` | module list |
| `src/server/daemon.rs` | new: start-up order, `setsid`, signals, lifetime, orderly exit |
| `src/server/pty.rs` | new: shell resolution, spawner thread, env, size clamp (only server file allowed `Command`) |
| `src/server/session.rs` | new: panes, parsers, reader threads, protocol messages, client queue, one-client rule |
| `src/server/listen.rs` | hand the accepted, verified, handshaken stream to the session as `Read + Write` halves (`try_clone`); keep every A1a check |
| `tests/static_scan.rs` | `Command` allowed in `server/pty.rs` too |
| `tests/pane.rs` | new, headless (below) |
| `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | message table; `t-rex serve` noted as internal; changelog entry |

## Tests (`tests/pane.rs` unless noted; Linux and macOS CI)

Every test runs the real binary (`env!("CARGO_BIN_EXE_t-rex")`) with `T_REX_RUNTIME_DIR` set to a temp dir it first
asserts is under the test's temp root, `T_REX_SERVE_IDLE_SECS` small, and a test client built on A1a's
`client::connect` + `wire`. Pane programs are fixed fixtures (`/bin/cat`, `/usr/bin/perl -e ...`), passed as `SHELL` in
the pane `env`. Every server started by a test is stopped in a guard (SIGTERM, then SIGKILL) so no test leaks a process.
New tests, by name:

- `pane_echoes_input` — `SHELL=/bin/cat`, input `hello\r`, a `rows` update shows `hello`.
- `pane_survives_detach_and_reattach` — detach, reconnect, `snapshot` shows the earlier text; the pane's pid is alive.
- `output_drained_while_detached` — a producer writes 8 MiB then a marker and exits while no client is attached; it
  finishes within 20 s (it would block on a full PTY otherwise); a new client sees `pane_exited` code 0 for it.
- `slow_client_never_blocks_panes` — a client that stops reading; a producer writes 16 MiB and exits within 20 s;
  server RSS stays under 200 MB; then the client reads again and gets a `full: true` update.
- `client_queue_is_bounded` — unit test (`session.rs` `#[cfg(test)]`) of the queue: the 65th message or the 4 MiB-th
  byte is refused and the pane is marked `needs_full`; positive control: a message fits after the writer drains one.
- `osc_buffer_capped_at_1024` — unit test with a `vt100::Parser` from the crate as configured in `Cargo.toml`: a 10 MiB
  OSC reaches `unhandled_osc` with its parameter at most 1024 bytes, and text after it renders (guard: turning on
  `vt100`'s default features fails it).
- `scrollback_capped` — 20000 lines in, scrollback holds 2000.
- `rows_frames_never_exceed_max_frame` — a 1000×1000 pane filled with wide characters: every `rows` frame ≤ `MAX_FRAME`.
- `resize_clamped` — rows/cols 0 and 5000 become 1 and 1000 in `list` and in the child's `TIOCGWINSZ` (perl).
- `child_sees_only_fds_0_to_2` — perl lists `/dev/fd`: only 0, 1, 2.
- `child_signal_mask_empty_sigpipe_default` — perl reports `sigprocmask` blocked set empty and `SIGPIPE` default.
- `server_runs_in_own_session` — started without a new process group: `getsid(server) == server pid`; survives
  `SIGHUP`; panes keep running.
- `serve_as_group_leader_keeps_group_and_says_so` — started with `process_group(0)`: the stderr line above, and it
  serves a pane.
- `server_exits_after_last_pane_closes` — `close_pane` on the only pane: the server exits, the socket is gone.
- `server_exits_when_idle_without_panes` — no pane created: exits after `T_REX_SERVE_IDLE_SECS`.
- `sigterm_hangs_up_panes_and_cleans_up` — two panes; SIGTERM: both children gone (reaped, no zombies), socket gone,
  attached client got `bye`.
- `second_client_refused` — second connection gets the error and is closed; the first still works.
- `pane_env_fixed_and_scrubbed` — env sent with `T_REX_RUNTIME_DIR=x`, `T_REX_FOO=y`, `TERM=dumb`, `KEEP=1`: the
  child sees `TERM=xterm-256color`, `T_REX_PANE=<id>`, `KEEP=1`, and no other `T_REX_*`; a bad name is dropped.
- `shell_resolution_order` — unit test of the resolver with injected env and passwd: absolute executable `$SHELL`;
  relative, missing or non-executable → passwd shell; both bad → `no usable shell` and no spawn.
- `unknown_and_malformed_messages_answered_not_fatal` — unknown `t`, bad JSON, missing field: error replies, the
  connection still works.
- `stalled_pane_input_does_not_block_others` — a pane that never reads stdin gets 1 MiB of input; another pane still
  echoes within 2 s.
- `no_agent_no_settings_works` — `HOME` and config dirs empty: serve, create a pane, echo works.
- Existing tests unchanged and green, including `tests/static_scan.rs`, `tests/socket.rs`, `tests/wire.rs`,
  `tests/init.rs`.

Gates (both OSes, the CI matrix from A1a): `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings`,
`cargo test --locked`, `cargo deny check`.

## What NOT to do

- No `unsafe`, no `pre_exec`, no `fork`; no new crate beyond the four pins; no `tokio`, no async.
- No raw pane bytes to a client, ever; no logging of input, output or cell text (stderr carries fixed messages only).
- No query replies, OSC 52/7501, title, `clean_cell`, settings file, prefix key, `t-rex attach` or UI (later children).
- No signal blocked in any thread; panes spawned only from the spawner thread.
- Do not change A1a's runtime-dir, lock, peer or handshake checks, or the usage text.
- Do not commit; leave changes in the working tree.

## Contract readers

- `docs/ui-protocol.md` (writer: this child): readers `src/wire.rs` (framing only, unchanged), `src/client/connect.rs`
  (unchanged), the A2 client (future), `tests/wire.rs` (unchanged).
- `src/server/listen.rs` `serve_handshakes` (`:125`, today echoes frames after the handshake; its only callers are tests:
  `tests/wire.rs` `handshake_succeeds`, `silent_peer_does_not_stall_others`): keep it for those tests, add the session
  hand-off as a new function used by `daemon.rs`.
- `src/main.rs` `args()` (`:31`) and the usage line (`:174`): reader `tests/init.rs` `init_usage_errors` (unchanged).
- Environment names `T_REX_SERVE_IDLE_SECS`, `T_REX_PANE` (new); `T_REX_RUNTIME_DIR` (A1a, unchanged).

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex serve owns panes that are real PTYs running the resolved shell; input reaches the pane and screen rows come back as cell data; a pane survives detach and reattach with its process alive.
  - id: M2
    text: Pane output is drained with no client attached and with a client that stops reading; a producer of 8-16 MiB finishes, server memory stays bounded, and the client later receives a full snapshot.
  - id: M3
    text: The server runs in its own session when not a group leader, survives SIGHUP, exits after its last pane closes or when idle with no panes, and on SIGTERM hangs up and reaps every pane, sends bye and removes its socket.
  - id: M4
    text: Pane children see only fds 0-2, an empty blocked-signal mask, default SIGPIPE, TERM=xterm-256color, T_REX_PANE set and no other T_REX_* name; sizes are clamped to 1..=1000.
must_not:
  - id: N1
    text: A stalled client or a pane that does not read its input blocks another pane or grows a queue past 64 messages or 4 MiB.   # mutants: blocking send instead of try_send; unbounded queue; write input without timeout
  - id: N2
    text: A rows frame exceeds MAX_FRAME, or raw pane bytes, input bytes or cell text reach stderr, a log or the client outside rows cells.   # mutants: send a 1000-row update in one frame; eprintln the input
  - id: N3
    text: An OSC buffers more than 1024 bytes (vt100 default features on).   # mutant: drop default-features = false
  - id: N4
    text: A pane child inherits a blocked signal or a non-standard fd, or a second client attaches while one is attached.   # mutants: block SIGUSR1 in the spawner thread; spawn from a thread that blocks signals; accept a second client
  - id: N5
    text: Server exit leaves a pane process, a zombie or the socket behind.   # mutants: skip killpg; skip reaping; skip socket removal
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    intent: "TBD after review"
  - id: E2
    kind: offline
    proves: [M1, M2, M3, M4]
    intent: "TBD after review"
interface:
  - t-rex serve (internal; usage text unchanged)
  - docs/ui-protocol.md v1 messages new_pane, input, resize, close_pane, snapshot, list, detach, rows, pane_exited, error, bye
  - env T_REX_SERVE_IDLE_SECS (1..=30), T_REX_PANE (set in panes)
```

Pre-fix note: new code, so the named tests are red before the change; each must_not's mutants (above, in comments)
are the red check, each caught by its named test and not by an earlier failure.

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
