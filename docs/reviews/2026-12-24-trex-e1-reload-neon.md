# Neon review of the t-rex window reload spec, rev 1 (2026-12-24)

Blind, read-only, `gemini-4-neon-medium`. File links removed.

### Machine & Scope
- Verified host: `m4-air.local` (`hostname && uname -n`).
- Reviewed [t-rex-v0.0.2-child-e1-reload-window.md] against `~/src/gitrepo/personal/t-rex` at `6aa16ee` (read-only; no files changed, no test suites run).

---

### 1. Does the reload lose or leak anything?

1. **Blocking — Re-attach race after `exec` drops the user's window (`another client is attached`)**
   - **Where:** [attach.rs:182-194], [attach.rs:285-307], [listen.rs:148-156], [session.rs:1648-1653], [ui-protocol.md:80].
   - **What goes wrong:** Because the spec forbids sending a message to the server before `exec` (and `reader` in the server-reader thread also holds a cloned `UnixStream`), the server only sees EOF after `execve` closes the `O_CLOEXEC` socket descriptors. The server then has to run `detach_output()`, join `reporter_thread`, and call `release()` before `attached` becomes `false`. Meanwhile, the new `t-rex attach` immediately connects, passes `client_handshake`, and hits `try_attach(attached)` in `listen.rs:148`. When `try_attach` returns `None`, the server sends `{"t":"error","msg":"another client is attached"}`. `attach::run()` does **not** retry (despite `docs/ui-protocol.md:80` stating clients should retry); it prints the error and exits `1`.
   - **Concrete example:** User presses `Ctrl+A R` while a pane is producing output. `exec` starts the new `t-rex attach`, which connects before the old connection's `reporter_thread.join()` finishes. The new client prints `t-rex attach: another client is attached` and exits to the outer shell.
   - **Fix:** Add a bounded retry loop (e.g. up to 1–2 s) on `"another client is attached"` in `attach::run()`.

2. **Blocking — Failed `exec` leaves panes blank and mouse tracking dead**
   - **Where:** [attach.rs:277], [attach.rs:344], [attach.rs:413-435], [terminal.rs:18-24].
   - **What goes wrong:** Change #3 calls `restore()` (`LeaveAlternateScreen`, `DisableMouseCapture`, `DisableBracketedPaste`, `disable_raw_mode`) before `exec`, and on failure re-sets up the terminal and shows a notice. Two pieces of client state are now out of sync with the terminal:
     1. `ratatui::Terminal` still holds its previous frame buffer, so `terminal.draw(...)` only paints the diff (the notice line) onto a blank alternate screen, leaving pane contents invisible until resized or redrawn.
     2. `mouse_capture` (`attach.rs:344`) is still `Wheel`/`Drags`/`Full`, so `capture != mouse_capture` (`attach.rs:414`) is false and mouse tracking is never re-enabled.
   - **Concrete example:** `--check` passes, the binary is replaced/unreadable before `exec`, `exec` fails with `ENOENT`/`EACCES`. Terminal re-enters alternate screen, notice appears, panes are completely blank, and mouse wheel/drag no longer works.
   - **Fix:** On failed `exec` recovery, call `terminal.clear()` and reset `mouse_capture = MouseCapture::Off`.

3. **Non-blocking — Keys typed during `--check` or right before `exec` are lost (or replayed on failure)**
   - **Where:** [attach.rs:324-340].
   - **What goes wrong:** The input thread keeps calling `event::read()` while the main thread blocks up to 3 s waiting on `attach --check` and until `execve` runs. Any key typed in that window is pulled out of the kernel tty buffer into the old process's `mpsc` queue (`rx`) and wiped when `exec` succeeds. Conversely, if `--check` times out after 3 s, those queued keys are suddenly replayed into the focused pane.
   - **Concrete example:** User presses `Ctrl+A R` and immediately types `git status\n` while `--check` takes 100 ms. The input thread drains `git ` into `rx`, `exec` wipes memory, and the new process only receives `status\n`.

4. **Non-blocking — `--check` child process leaks (zombie, stdin theft, pipe deadlock) if not handled carefully**
   - **Where:** Spec Change #2 (`t-rex-v0.0.2-child-e1-reload-window.md:23`).
   - **What goes wrong:**
     - If a timed-out `--check` child is killed with `kill()` without calling `wait()`, it remains a zombie for the lifetime of the old client.
     - If `--check`'s `stdin` is not `Stdio::null()`, a broken binary can read from the terminal's `stdin`.
     - If `--check`'s `stdout`/`stderr` is `Stdio::piped()` and a broken binary writes more than the OS pipe buffer (~64 KiB) before exiting, polling `try_wait()` without draining the pipe deadlocks until the 3 s timeout.
   - **Concrete example:** A broken wrapper prints a large stack trace to stderr and exits 1; the client hangs for 3 s and reports `reload: no answer` instead of failing immediately with the first line.

5. **Non-blocking — `Step::Reload` must match `Step::Detach` in `session.rs` batch/drag handling**
   - **Where:** [session.rs:451-457], [session.rs:467], [session.rs:647-654], [session.rs:747-758], [session.rs:1580], [session.rs:1649], [session.rs:1804].
   - **What goes wrong:** If `batch_events` / `flush_batch_keys` don't stop on `Step::Reload` the way they stop on `Step::Detach`, keys or pastes after `Ctrl+A R` in the same event batch will still be forwarded to the pane. Also, `Drag::Program` is only ended by `end_drag_before_detach` (a program mid-drag would stay stuck if the user reloaded while holding a mouse button).
   - **Signals & FDs:** `signal_hook` handlers (`terminal.rs:69-77`) reset to `SIG_DFL` on `execve` and are re-registered by the new process; Rust's `UnixStream` and pipes are `O_CLOEXEC`. No FD or signal leak beyond the server-socket close race in finding #1.

---

### 2. Can the `event::read()` input thread and `watch_terminal` do harm before, during, or after a failed `exec`?

1. **Blocking — `watch_terminal` can `exit(128)` mid-`--check` and orphan the child**
   - **Where:** [terminal.rs:54-61], [attach.rs:347-350].
   - **What goes wrong:** `watch_terminal` polls `stop_flags` every 100 ms and calls `restore(); std::process::exit(128)` if any stop flag (`SIGTERM`/`SIGHUP`/`SIGINT`) has been set for ≥1 s. Because the main loop is blocked waiting up to 3 s for `--check` (so it doesn't reach `attach.rs:347`), a signal arriving during a hanging `--check` kills the client at 1 s without killing the `--check` child, leaving the hanging child running (violating `RL-N2`).
   - **Concrete example:** User triggers `Ctrl+A R` against a hanging binary, then closes the terminal (`SIGHUP`) 0.5 s later. At 1.5 s `watch_terminal` calls `exit(128)` while the hanging `--check` process stays alive.
   - **Fix:** Poll `stop_flags` inside the `--check` wait loop so the main thread kills+reaps the child and exits cleanly before `watch_terminal`'s 1 s deadline.

2. **Blocking — `event::read()` thread can die silently after `restore()` + failed `exec`, leaving the window deaf to input**
   - **Where:** [attach.rs:324-340], [terminal.rs:18-24].
   - **What goes wrong:** Between `restore()` (raw mode OFF, canonical/echo/`ISIG` ON) and a failed `exec()` + re-enable raw mode, the input thread is still blocked in `crossterm::event::read()`. If `event::read()` returns `Err(_)` (e.g. `EINTR`/terminal mode change error), the loop `while let Ok(first) = event::read()` exits silently. Because `server_tx` still holds a clone of `tx`, `rx` never disconnects — the UI stays drawn and server output keeps updating, but all keyboard and mouse input is permanently dead.
   - **Concrete example:** `restore()` turns off raw mode, a signal or terminal error interrupts `event::read()`, `exec()` fails, terminal is restored to raw mode, and the user can no longer type anything or even press `Ctrl+A d`.
   - **Fix:** Either log/signal input-thread exit (e.g. send a `Msg::InputClosed` on exit so the main loop can respawn or exit cleanly), or avoid tearing down `watch_terminal` before `exec` (setting `watcher_done = true` before `exec` would also permanently kill `watch_terminal` if `exec` fails).

---

### 3. Is `attach --check` really free of effects on the server and on a second attached client?

- **When a client IS already attached (the reload case, or a second attached client):** **Yes, free of effects on the attached client.** In [listen.rs:141-156], `serve_clients` runs `server_handshake_with_stop`, then `try_attach(attached)` returns `None`, writes `{"t":"error","msg":"another client is attached"}` to the check socket, and continues. The attached client's layout, sizes, and session are untouched.
- **Non-blocking — When NO client is attached (e.g. standalone `t-rex attach --check` against a running detached server):** **Not completely free of effects.**
  - **Where:** [listen.rs:148-197], [session.rs:1592-1609].
  - **What goes wrong:** `try_attach(attached)` **succeeds**, spawns a full `session::handle` thread, calls `engine.begin_attachment(...)` (which cancels any prior draining attachment's `closer()`), and holds `attached = true` until `session::handle` sees EOF and finishes `reporter_thread.join()` + `release()`. A real `t-rex attach` connecting immediately after `attach --check` exits can be rejected with `"another client is attached"`.
  - **Concrete example:** A script runs `t-rex attach --check && t-rex attach` against a detached server. `--check` exits 0 as soon as the handshake finishes, and `t-rex attach` immediately connects while the server is still tearing down `--check`'s `session::handle`, failing with `another client is attached`. (Fixed in practice if `attach::run()` retries on `"another client is attached"`, per finding #1.)
- **Note on terminal/env guards:** [attach.rs:141-148] rejects non-TTY `stdin`/`stdout` and `T_REX_PANE` with exit code 2. `attach --check` must bypass `is_terminal()` (since reload runs it with redirected stdio) and should decide whether `T_REX_PANE` is bypassed too.

---

### 4. Is a fact in the spec wrong, or does a test in the list pass without checking its point?

1. **Blocking — Fact 2 contradicts Tests 2 and 3 on Linux CI**
   - **Where:** Spec Fact 2 (`t-rex-v0.0.2-child-e1-reload-window.md:14`) vs Tests 2 & 3 (`t-rex-v0.0.2-child-e1-reload-window.md:49-50`).
   - **What goes wrong:** Fact 2 explicitly states: *"On Linux [`current_exe()`] gives the file behind the link; there a reload starts the same file again."* Yet Tests 2 (`reload_starts_the_new_file`) and 3 (`reload_needs_a_good_check`) start the client through a symlink in a scratch folder and then repoint/remove that symlink to verify reloading a new or broken binary. Because `current_exe()` resolves `/proc/self/exe` on Linux, Tests 2 and 3 will still execute the original binary and **fail on Linux CI**.
   - **Concrete example:** On Ubuntu CI, `link -> copy1`, client saves `current_exe()` = `.../copy1`, test repoints `link -> copy2` (or deletes `link`), presses `Ctrl+A R`, and client reloads `copy1` instead of `copy2` (or succeeds instead of failing on dangling link).

2. **Blocking — Test 1 (`reload_keeps_the_panes`) passes on the base without checking its point**
   - **Where:** Spec Test 1 (`t-rex-v0.0.2-child-e1-reload-window.md:48`) and [keys.rs:200-220].
   - **What goes wrong:** Test 1 asserts: *"same process id of the client, same pane process ids, the counter went on, same layout and focus, and a typed command works."* On base `6aa16ee`, `Ctrl+A R` is `Action::Nothing` — every single one of those assertions is already true when reload does nothing, so the test is **green on the base** instead of red.
   - **Concrete example:** Implementing nothing for `Step::Reload` (or dropping `Step::Reload` in `send_steps`) still passes Test 1.
   - **Fix:** Test 1 must also assert a positive proof that `exec` actually ran (e.g. seeing the alternate-screen leave + re-enter transition in the PTY stream, or reloading a binary/wrapper that records an invocation marker).

3. **Non-blocking — Test 2's macOS verification method and Test 4's raw-mode check are fragile as phrased**
   - **Where:** Spec Tests 2 & 4 (`t-rex-v0.0.2-child-e1-reload-window.md:49,51`).
   - **What goes wrong:**
     - Test 2 says *"its open text file, read from the system"*. On macOS, `proc_pidpath` returns the symlink path passed to `exec`, not the resolved target, so checking the process path won't distinguish `copy1` from `copy2` unless you inspect the executable's inode/vnode (`lsof -p <pid> -d txt`) or give `copy2` distinct observable behavior.
     - Test 4 says *"the terminal is not in raw mode at the moment of `exec`"*. From outside the PTY, the new `t-rex attach` re-enables raw mode milliseconds after `exec`, so an external `tcgetattr` poll cannot reliably catch cooked mode unless Test 4 swaps in a helper binary/script that checks `tcgetattr` (or `stty`) on startup before exiting/execing.

4. **Non-blocking — `--check` output stream (`stdout` vs `stderr`) is unspecified**
   - **Where:** Spec Change #2 & #4 (`t-rex-v0.0.2-child-e1-reload-window.md:23,25`), [main.rs:182].
   - **What goes wrong:** An older `t-rex` without `--check` (Test 3) writes `usage: ...` to `stderr` and exits `2` (`main.rs:182`), and all `attach.rs` errors go to `stderr`. The spec doesn't say whether `--check` prints its error line to `stderr` or `stdout`, nor which stream the parent reads. Specify: `--check` writes its error line to `stderr`; reload reads `stderr` (falling back to `stdout` if `stderr` is empty).

---

### 5. Is there a simpler way with the same result?

1. **Preserve the symlink path on both macOS and Linux using `argv[0]` when it contains `/`:**
   At startup of `attach::run()`, if `std::env::args_os().next()` contains a `/`, join it with `std::env::current_dir()` (if relative) and use that path; only fall back to `std::env::current_exe()` when `argv[0]` has no `/` (launched via `PATH`, where macOS `current_exe()` already keeps the `~/.local/bin/t-rex` symlink). That is ~5 lines, never searches `PATH`, and makes symlink-based reload and Tests 2, 3, and 4 work identically on macOS and Linux CI.
2. **Use the already-documented retry in `attach::run()` instead of any reload protocol:**
   Retrying `"another client is attached"` for 1–2 s in `attach::run()` solves both finding #1 (reload race) and finding #3 (detached `--check` race) in ~10 lines while fulfilling [ui-protocol.md:80], with zero server changes.

---

**Changed files:** none (read-only spec review).

VERDICT: READY WITH FIXES

