# Neon review: t-rex v0.0.2 child A2a spec rev 1 (2026-12-20)

**Verdict: NOT READY**

### Blocking findings

1. **`clean()` does not strip escape sequences (`src/sanitize.rs:1-25`) — contradicts Facts, Change #6, and `widget.rs` tests.**
   `sanitize::clean` only drops `char::is_control` and `is_invisible`; it does not parse or remove CSI/OSC bodies. `clean("\u{1b}]0;x\u{7}A", 8)` returns `"]0;xA"` (not `"A"`) and `clean("\u{1b}[2J", 8)` returns `"[2J"` (not `""`/space). Writing multi-character text into one ratatui cell also corrupts terminal column alignment. Note also that in `tests/attach.rs`, the server's `vt100` already consumes those escapes before cells cross the wire, so `widget.rs` unit tests are the sole catch for Mutant 1 (`AT-N1`).
   *Fix:* Add `sanitize::clean_cell` (per `docs/plans/t-rex-v0.0.2-panes.md` threat model) that strips CSI/OSC sequences, controls, bidi, and invisible characters and caps combining marks, or update Change #6 and `widget.rs` tests to match a defined escape-stripping cell sanitizer.

2. **`AT-N2` stays green on Mutant 2 (`src/client/connect.rs:12-23`, `src/server/daemon.rs:67`).**
   If `connect` skips `check_dir`, a 0755 or symlink runtime dir returns `ServerNotRunning` and triggers `start_server()`. `t-rex serve` then fails its own `runtime::ensure_dir` (`daemon.rs:67`) and exits 1 without creating a socket. `attach` retries for 3 s, prints `server did not start`, and exits 1 with no socket and no running server — passing the spec's test ("exit 1, no server started, no socket created").
   *Fix:* In `tests/attach.rs`, assert stderr contains `runtime dir unsafe` (not `server did not start`) and completes in `< 1 s` (proving no spawn/retry).

3. **`AT-N4` stays green on Mutant 4's panic-hook half.**
   With Rust's default `panic = "unwind"`, removing the panic hook still runs the `Drop` guard during unwinding, leaving the PTY in canonical+echo mode with `LeaveAlternateScreen` written last.
   *Fix:* In `tests/attach.rs`, assert `LeaveAlternateScreen` (`\x1b[?1049l`) appears *before* the panic message in the PTY output stream.

4. **`nix` `"term"` feature is not enabled (`Cargo.toml:13`).**
   `Cargo.toml:13` enables `["socket", "fs", "user", "process", "signal", "poll"]` without `"term"`. Under `#![forbid(unsafe_code)]`, neither `attach.rs` (saving/restoring termios) nor `tests/attach.rs` (asserting canonical mode and echo) can call `tcgetattr`/`tcsetattr`, and `Cargo.toml` is omitted from `## Files`.
   *Fix:* Add `Cargo.toml` to `## Files` and enable `"term"` on `nix` (zero new crates; already crate-proved in the parent plan).

5. **`spawn.rs` static-scan rule leaves `AT-N3` loopholes (`tests/static_scan.rs:73`).**
   Checking only for `current_exe()`, `"serve"`, and the absence of `.args(`/`.env(`/`Stdio::inherit`/`Stdio::piped` still permits: (a) omitting `.stderr(Stdio::null())` (Rust inherits stderr by default, letting the server write to the user's terminal), (b) chaining a second `.arg("--x")`, and (c) `Command::new("other")` alongside a `current_exe()` call.
   *Fix:* Require `.stdin(Stdio::null())`, `.stdout(Stdio::null())`, `.stderr(Stdio::null())`, `Command::new(` using `current_exe()`, and at most one `.arg(` (specifically `.arg("serve")`); test omitting `.stderr(Stdio::null())` and adding `.arg("--x")`.

### Non-blocking findings

- **`new_pane` omits `env`/`cwd` (`src/server/pty.rs:85`, `src/server/session.rs:1656`, `2059`).** `pty::open` calls `env_clear()`, so omitting `env` starts the shell without `PATH`/`HOME`. Specify sending `env` (`[[k, v], ...]`) and `cwd` in `new_pane`, and state whether `T_REX_PANE` nesting refusal is in A2a or deferred.
- **`another client is attached` race (`src/server/listen.rs:155-161`).** The server writes the error frame and closes right after handshake; sending `list` can hit `BrokenPipe`. Specify reading any queued server frame on write failure, and entering raw mode only after `list` succeeds.
- **`pane_exited` `status` shape (`src/server/session.rs:874-880`).** `status` is `{"code": N}` or `{"signal": N}`; specify how Change #9 formats `<status>`.
- **Factual nit & scope.** `tests/pane.rs` does not run in a PTY (uses `Command` + `UnixStream`); point `tests/attach.rs` to `pty_process::blocking`. Scope covers 5 behaviours across 13 files (exceeding the 3-behaviour cap, though matching the operator-approved A2a–A2d split).

**Files changed:** none (read-only review).
