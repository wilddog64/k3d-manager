# t-rex v0.0.2 child A2a: `t-rex attach` with one pane (rev 2)

**Status:** LANDED — t-rex@e78e1e10 (auto: land 2026-12-20; verify pending); rev 2, 2026-12-20 (Claude); Neon blind review of rev 1 (NOT READY, 5 blocking) folded in
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Approve all four (Recommended)" (operator, 2026-12-20, to the question card that listed AT-E1, AT-E2, AT-E3 and AT-E4 in full and asked "Do you approve these four?")
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (Children table: A2; split into A2a-A2d, operator 2026-12-20: "Approve 4 children (Recommended)")
**Depends on:** A1a, A1b-1, A1b-2a, 2b-1a, 2b-1b, 2b-1c, 2b-2: all LANDED on `v0.0.2` (head `6b3a878`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Gate change approved:** operator, 2026-12-20: "Approve spawn.rs (Recommended)", to "t-rex attach must start the server when none runs. Today a static test allows program starts in two files only: source.rs and server/pty.rs. I propose one new file, src/client/spawn.rs. It may start only the t-rex program itself, with the one argument "serve". Its output goes nowhere. The static test checks this exact rule. The socket stays in client/connect.rs only. Do you approve this gate change?"
**Risk:** medium: first program that puts the user's real terminal in raw mode and draws another program's output on it

## Goal

Today the server runs panes, but nothing shows them. After this child, `t-rex attach` starts the server if none runs, joins
the one session, shows one pane on the whole terminal, sends the keys to it, and detaches with Ctrl+B then `d`. The pane
keeps running; `t-rex attach` again shows it. The user's terminal is put back as it was after detach, after a signal and
after a panic.

Not here: split, focus, close, layout (A2b); settings file, configurable prefix, application cursor and keypad modes,
bracketed paste (A2c); items view, `sources.json`, version bump (A2d). Plain `t-rex` and `t-rex --once` do not change.

## Facts (t-rex `6b3a878`, read 2026-12-20)

- Protocol: `docs/ui-protocol.md` (t-rex-ui v1): handshake, then `new_pane`, `input`, `resize`, `snapshot`, `subscribe`,
  `list`, `detach`; the server sends `screen` (parts, `last`), `rows`, `resync`, `pane_exited`, `error`, `bye`. One
  client at a time (`another client is attached`). A cell is `[text, width, attrs]`; width 0 is the trailing half.
- `src/client/connect.rs:12` `connect(dir, uid)` checks the runtime directory, the socket owner and mode, and the peer
  uid; `wire.rs` has `read_frame`, `write_frame`, `client_handshake`.
- `src/server/daemon.rs:42` `serve()` closes inherited descriptors, calls `setsid`, makes the runtime directory and
  listens; it returns 3 when a server already runs; it exits after an idle time when no pane is left.
- `tests/static_scan.rs`: socket names (`UnixStream`, `std::os::unix::net`) only in `server/listen.rs`,
  `client/connect.rs`, `wire.rs` (`SOCKET_FILES`, line 19); the text `Command` only in `source.rs` and `server/pty.rs`
  (line 73), anywhere in the file, comments included.
- `tests/init.rs:289` `init_usage_errors` expects the stderr to contain
  `usage: t-rex [--config PATH] [--once] | t-rex init [--config PATH]`.
- `src/sanitize.rs:1` `clean(s, max)` removes control and invisible characters one by one; it does **not** remove the body of an escape sequence (`clean("\u{1b}[2J", 8)` is `"[2J"`, Neon). The full cell cleaner `clean_cell` belongs to child B1.
- `src/server/pty.rs:85-91` starts the shell with `env_clear()` and only the `env` pairs of `new_pane` (plus `TERM` and `T_REX_PANE`); without `env` the shell has no `PATH` or `HOME`.
- `pane_exited` `status` is `{"code":N}` or `{"signal":N}` (`src/server/session.rs:874-880`).
- `Cargo.toml:13` enables `nix` features `socket, fs, user, process, signal, poll`, not `term`.
- `tests/pane.rs` drives the server through `Command` and a socket, not a pty; a pty for tests comes from `pty_process::blocking` (as `src/server/pty.rs` uses it).
- `src/main.rs` already has a `Restore` drop guard for raw mode and the alternate screen (viewer).

## Change

1. **Command line.** `t-rex attach` (no other argument) runs the client. Any other argument after `attach` is a usage
   error, exit 2. The usage line becomes
   `usage: t-rex [--config PATH] [--once] | t-rex init [--config PATH] | t-rex attach` (the old text stays a prefix, so
   `init_usage_errors` passes untouched). `t-rex`, `t-rex --once`, `t-rex init`, `t-rex serve` behave as before.
   `t-rex attach` on stdin or stdout that is not a terminal: message `t-rex attach: needs a terminal`, exit 2, nothing
   started. `T_REX_PANE` set in the environment (attach inside a t-rex pane): `t-rex attach: already inside a t-rex pane`,
   exit 2, nothing started.
2. **Connect or start.** `src/client/connect.rs` gets a small connection type (for example `Conn`) with `send(&Value)`,
   `recv() -> Value` and a reader clone, so no other file names a socket type. `attach` calls `connect`; on
   `ServerNotRunning` it calls `client::spawn::start_server()` and retries `connect` every 50 ms for up to 3 s; then
   `t-rex attach: server did not start`, exit 1. Any other `connect` error (not yours, wrong mode, symlink) is printed
   as `t-rex attach: <error>` (the `RuntimeError` text, for example `runtime dir unsafe: …`) and exit 1, at once, and the
   server is **not** started.
3. **`src/client/spawn.rs`** (new; the only new file allowed to name `Command`): `start_server()` runs
   `Command::new(std::env::current_exe()?)` with exactly one `.arg("serve")`, `.stdin(Stdio::null())`,
   `.stdout(Stdio::null())`, `.stderr(Stdio::null())`, and does not wait for it. No other program, no other argument, no
   shell, no environment change.
4. **Join the session.** After the handshake: `list`; if a pane is alive, use the one with the smallest id; else
   `new_pane` with the terminal size, `cwd` = the current directory, and `env` = those of `HOME`, `PATH`, `USER`,
   `LOGNAME`, `SHELL`, `LANG`, `LC_ALL`, `LC_CTYPE` that are set (nothing else). Then `subscribe`, then `snapshot` for
   that pane, and `resize` to the terminal size if the pane's size differs. Raw mode and the alternate screen start only
   after the `list` reply. If a write fails or the connection closes before that, read any frame already sent: an
   `error` frame (for example `another client is attached`) is printed as `t-rex attach: <msg>`, exit 1, terminal
   untouched.
5. **Screen model** (`src/client/screen.rs`, new): one pane's rows of cells, size, cursor, cursor visibility. `screen`
   parts replace rows and become visible at `last: true`; `rows` replaces each listed row; `resync` marks the pane stale,
   keeps the old picture and sends `snapshot`. Frames for another pane id are ignored.
6. **Cell widget** (`src/client/widget.rs`, new): draws the model into a ratatui buffer. A cell's text is drawn only
   when it is at most 16 bytes and none of its characters is a control character (`char::is_control`) or one of the
   invisible characters `sanitize.rs` lists (make that check `pub(crate)`); otherwise, and for an empty text, a space is
   drawn. (Full cell cleaning is child B1.) Width 2 takes two columns, width 0 draws nothing. Colours and
   bold, dim, italic, underline, inverse map to ratatui styles; anything else is ignored. Cells outside the terminal are
   clipped. The cursor is placed when visible and inside the area.
7. **Keys** (`src/client/keys.rs`, new): crossterm key events to bytes: printable characters as UTF-8, Enter `\r`,
   Backspace `0x7f`, Tab `\t`, Esc `0x1b`, Ctrl+`a`..`z` as `0x01`..`0x1a`, arrows `ESC [ A`..`D`, Home `ESC [ H`, End
   `ESC [ F`, Delete `ESC [ 3 ~`, PageUp `ESC [ 5 ~`, PageDown `ESC [ 6 ~`. Other keys are dropped. The prefix is fixed
   to Ctrl+B in this child: prefix then `d` detaches; prefix twice sends one `0x02`; prefix then any other key sends
   nothing. Bytes go out as `input` in frames of at most 65536 bytes.
8. **Terminal size.** On a crossterm resize event: `resize` the pane to the new size (clamped to 1..=1000 by the server).
9. **Ending.** Detach: send `detach`, restore the terminal, print `t-rex: detached`, exit 0. `pane_exited` for the
   shown pane: restore, print `t-rex: pane exited (code N)` or `(signal N)`, exit 0. `bye` or a closed connection: restore, print
   `t-rex: server closed`, exit 1. An `error` frame: shown on the bottom row for 3 s, the session goes on.
10. **Restore.** Raw mode and the alternate screen are entered once and undone by one function used by: a drop guard, a
    panic hook (installed before raw mode; it restores, then calls the previous hook), and SIGTERM, SIGHUP and SIGINT
    (signal-hook flags checked in the event loop at least every 100 ms). The panic hook restores **before** it calls the
    previous hook, so the panic message lands on the normal screen. After restore the outer terminal is in the state it
    had before (crossterm's raw mode saves and sets back termios).
    **Closed terminal (Claude, 2026-12-20, found at verification):** crossterm 0.29.0 `event/source/unix/mio.rs` loops for
    ever on `read` = 0 after a hang-up, so `event::poll` never returns and the flags are not checked: the client used a
    CPU core until killed (3 of 3 on m4, macOS 27.3; 12 left-over processes). A watcher thread polls stdin about every
    100 ms, asking for `POLLIN` (macOS reports `POLLHUP` only then; measured 0x11 with `POLLIN`, nothing with an empty
    set), and on hang-up restores and exits 128. The same thread ends the client when a stop flag is unhandled for 1 s.
    The server and shell keep running. Test `closed_terminal_ends_attach_and_keeps_the_shell`; mutant: no watcher
    (red). The mutant "empty event set" stays green in the test: signal-hook replaces an ignored SIGHUP, so the 1 s rule
    ends the client. Only a client without a controlling terminal needs the poll itself; Claude checked that case by hand
    (exits in 0.1 s; with the empty set it does not exit). Accepted, not covered by an automatic test.
11. **Docs.** `README.md`: a short "attach" section (start, detach with Ctrl+B `d`, reattach). `CHANGELOG.md`: one line
    under the unreleased version. `docs/ui-protocol.md` does not change.

## Landed tests that change (only these; only the named line)

- `tests/static_scan.rs` `violations`: the `Command` rule allows `["source.rs", "server/pty.rs", "client/spawn.rs"]`;
  a new rule for `client/spawn.rs`: exactly one `Command::new(` and its argument contains `current_exe()`; exactly one
  `.arg(` and it is `.arg("serve")`; it contains `.stdin(Stdio::null())`, `.stdout(Stdio::null())` and
  `.stderr(Stdio::null())`; it does not contain `.args(`, `.env(`, `.envs(`, `.env_clear(`, `"sh"`, `Stdio::inherit`
  or `Stdio::piped`. `SOCKET_FILES` does not change.

## New tests

- `tests/static_scan.rs`: the new `spawn.rs` rule accepts the real file and rejects copies with: `.arg("-c")` instead
  of `serve`; a second `.arg("--x")`; `.env(`; `Stdio::inherit()`; no `.stderr(Stdio::null())`; a second
  `Command::new("other")` (six cases); `session.rs` with `Command` is still rejected.
- `src/client/keys.rs` unit tests: every mapping of point 7; prefix `d` gives detach; prefix twice gives `[0x02]`;
  prefix `x` gives nothing; a 70000-byte paste of characters is split into frames of at most 65536.
- `src/client/screen.rs` unit tests: parts apply only at `last`; `rows` replaces only listed rows; `resync` keeps the
  old picture, marks stale and asks for `snapshot`; another pane id is ignored.
- `src/client/widget.rs` unit tests on a `TestBackend` buffer: cells `"\u{1b}]0;x\u{7}A"`, `"\u{1b}[2J"`,
  `"\u{202e}x"` and a 17-byte text each draw a space and the buffer holds no ESC; positive controls: `A`, `e\u{301}`
  and bold render; `中` with width 2 takes two columns; width 0 draws nothing; clipping at a smaller area.
- `tests/attach.rs` (new, runs `t-rex attach` in a pty from `pty_process::blocking`, with its own runtime directory
  through `T_REX_RUNTIME_DIR`):
  - no server: attach starts one, a shell prompt shows; `echo t-rex-$((6*7))` shows `t-rex-42`;
  - Ctrl+B `d`: exit 0, `t-rex: detached`; the server and the shell are still alive (`list` over a second connection);
    attach again: `t-rex-42` is still on the screen;
  - a second `t-rex attach` while one is attached: exit 1, message, the first is not disturbed;
  - a runtime directory with mode 0755, and one that is a symlink: exit 1 within 1 s, stderr contains
    `runtime dir unsafe` and not `server did not start`, no socket created (another owner stays covered by the
    existing injected-uid unit tests of `runtime.rs`);
  - the shell prints `printf '\033]0;PWNED\007\033[?1049l\033]52;c;SGVsbG8=\007visible'`: the bytes t-rex writes to its
    pty contain `visible` and none of `]0;`, `]52;`, `?1049l` after the attach start sequence;
  - SIGTERM, then SIGHUP, then a debug-only panic: each time the pty is back in canonical mode with echo
    (`nix::sys::termios::tcgetattr` on the pty), and `ESC [ ? 1049 l` is written; in the panic case it comes **before**
    the panic message in the output. The panic case uses `T_REX_TEST_PANIC_AFTER_DRAW=1`, read only under
    `#[cfg(debug_assertions)]`;
  - the shell started by attach has `PATH` and `HOME` (`echo $HOME` shows the test's HOME); `T_REX_PANE=1 t-rex attach`:
    exit 2, `already inside a t-rex pane`;
  - `t-rex attach extra`: exit 2 with the usage line; stdin not a terminal: exit 2, `needs a terminal`, no server.
- `tests/init.rs`: one new test: `t-rex --once` and `t-rex` (viewer, with a config) create no runtime directory and no
  socket (the existing ones stay unchanged).

## Mutants (Claude, one at a time, each must turn a test red)

1. `widget.rs`: `clean` removed (raw cell text drawn).
2. `connect`: the runtime-directory check skipped before `start_server`.
3. `spawn.rs`: `.arg("serve")` replaced by `.args(["serve", "--x"])`; and `Stdio::null()` for stderr replaced by inherit.
4. Restore: the panic hook not installed (the drop guard alone restores after the message: the order test goes red); the SIGTERM flag not checked.
5. `keys.rs`: prefix twice sends nothing.
6. `screen.rs`: `resync` clears the picture instead of keeping it.
7. Attach: `subscribe` not sent (live output never shows).

## Files

| File | Change |
|---|---|
| `Cargo.toml` | `nix` feature `term` added (no new crate) |
| `src/main.rs` | `attach` argument, usage line |
| `src/sanitize.rs` | the invisible-character check made `pub(crate)` (no behaviour change) |
| `src/client/mod.rs` | new modules |
| `src/client/connect.rs` | connection type |
| `src/client/spawn.rs` | new |
| `src/client/attach.rs` | new: connect or start, join, event loop, ending, restore |
| `src/client/screen.rs`, `src/client/widget.rs`, `src/client/keys.rs` | new |
| `tests/static_scan.rs` | the `Command` rule and the `spawn.rs` rule |
| `tests/attach.rs` | new |
| `tests/init.rs` | one new test |
| `README.md`, `CHANGELOG.md` | attach section; one line |
| `src/wire.rs` | added at land (operator, 2026-12-20): `client_handshake_with` sets the read timeout before it writes, and does not fail when resetting it fails after the reply was read (macOS returns `InvalidInput` once the server has closed) |
| `tests/wire.rs` | added at land (operator, 2026-12-20): regression test for a server that replies and closes at once |

**Scope addition:** "Approve both files (Recommended)" (operator, 2026-12-20, to "The shared handshake function in src/wire.rs has an old bug on macOS. … Do you approve that A2a also changes these two files?"). Found by Claude outside the sandbox: a second `t-rex attach` printed `server closed` (`client_handshake` → `Io(InvalidInput)`) instead of `another client is attached`.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| usage line | `src/main.rs:181` (writer); `tests/init.rs:289` (reader, prefix match) | old text stays a prefix |
| runtime directory and socket | writer `server/listen.rs:40`; reader `client/connect.rs:12`; `tests/socket.rs`, `tests/runtime.rs` | new reader `client/attach.rs` through `connect` only |
| t-rex-ui v1 (`docs/ui-protocol.md`) | server `server/session.rs`; test clients in `tests/pane.rs` | first real client; protocol unchanged |
| `t-rex serve` | `src/main.rs:189`; scripts | started by `client/spawn.rs` |
| static scan allowlists | `tests/static_scan.rs:19`, `:73` | `client/spawn.rs` added to the `Command` rule only |

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all), `cargo deny check` green on m4.
- `#![forbid(unsafe_code)]` stays; no new crate (only the `nix` feature `term`); no change under `src/server/` or to `docs/ui-protocol.md`.
- Report each Acceptance item with its command and output.

## What NOT to do

- Do not name a socket type outside `server/listen.rs`, `client/connect.rs`, `wire.rs`.
- Do not write the word `Command` in any file except `source.rs`, `server/pty.rs`, `client/spawn.rs`, comments included.
- Do not start any program but `current_exe()` with `serve`; never a shell.
- Do not draw a cell's text without the check of point 6; do not enable bracketed paste, mouse capture or any terminal
  mode beyond raw mode and the alternate screen.
- Do not change the server, the protocol, the viewer, or `init`.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`. If a step cannot be done as written, stop
  and report which step and why.

## Acceptance

```yaml
must:
  - id: AT-M1
    text: With no server running, `t-rex attach` starts one, shows a shell, sends keys to it, and after Ctrl+B d a second `t-rex attach` shows the same shell with its output.
  - id: AT-M2
    text: Plain `t-rex` and `t-rex --once` behave as in v0.0.1 and create no socket, runtime directory or process; `init_usage_errors` passes unchanged.
must_not:
  - id: AT-N1
    text: Bytes from a pane change the user's real terminal (title, alternate screen, clipboard). (Mutant 1, the point-6 check removed.)
  - id: AT-N2
    text: The client starts a server or sends input when the runtime directory or socket is not the user's. (Mutant 2.)
  - id: AT-N3
    text: The client starts any program other than `t-rex serve`, or lets the server write to the user's terminal. (Mutant 3; static scan.)
  - id: AT-N4
    text: The user's terminal stays in raw mode or on the alternate screen after detach, SIGTERM, SIGHUP or a panic. (Mutant 4.)
  - id: AT-N5
    text: attach keeps running, or uses CPU, after its terminal is closed. (Test `closed_terminal_ends_attach_and_keeps_the_shell`; red on the code before the watcher.)
evidence:
  - id: AT-E1
    proves: [AT-M1, AT-M2]
    mode: offline
    intent: In a test terminal, t-rex attach starts the server, runs a command, detaches and attaches again; the command's output is still there. Plain t-rex stays the old viewer and starts nothing.
  - id: AT-E2
    proves: [AT-N1, AT-N2, AT-N3]
    mode: offline
    intent: A pane prints tricks that would change your terminal's title, screen or clipboard; none reach your terminal. attach refuses a folder or socket that is not yours, and it can start only t-rex serve.
  - id: AT-E3
    proves: [AT-N4, AT-N5]
    mode: offline
    intent: We stop t-rex attach by detach, by a stop signal, by closing the window and by a crash; each time your terminal works normally afterwards.
  - id: AT-E4
    proves: [AT-M1, AT-N4]
    mode: live
    intent: On m4 in iTerm2 and Terminal.app you run t-rex attach, type a command, press Ctrl+B then d, close the window, open a new one and attach again; the command's output is still there and the terminal behaves normally.
interface:
  - "t-rex attach"
```

## Review history

- rev 1 → rev 2 (Neon, 2026-12-20, NOT READY, 5 blocking, all taken over): `clean` does not strip escape bodies (own
  cell check instead, full cleaning stays B1); the unsafe-directory test would pass with the check removed (stderr text
  and 1 s bound); the panic test would pass with the hook removed (order of leave sequence and message); `nix` `term`
  missing; the spawn rule had holes (exact `Command::new`, one `.arg`, three `Stdio::null()`). Non-blocking, also taken
  over: `env` and `cwd` in `new_pane`, the nesting refusal, the race with `another client is attached`, the `status`
  shape, the pty source for tests.
