# t-rex v0.0.2 child E1: reload the window with the prefix and R

**Status:** LANDED — in t-rex v0.0.2. Before: SPEC rev 2, 2026-12-24 (Claude), after the blind Neon review of rev 1 ([`review`](../reviews/2026-12-24-trex-e1-reload-neon.md): READY WITH FIXES, 6 blocking, all findings in). LANDED t-rex `46c672e`: first part by Luna, rest and tests by Claude, blind code review by Neon (READY WITH FIXES, all repaired). RL-E1 passed offline; RL-E2 passed live 2026-12-24 (operator): the same window process went from `ac29e38` to `3ddbd63`. Three files outside the frozen list were approved by the operator, 2026-12-24: "yes"
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (to "Do you approve these four checks, so that Luna can build the new keys and the window reload in t-rex?", VK-E1, VK-E2, RL-E1, RL-E2)
**Exception approved:** operator, 2026-12-24: "approved" (to "Do you approve that the new file `src/client/reload.rs` in t-rex may start t-rex itself, with exactly these two commands?", `attach --check` and `attach`)
**Asked by:** operator, 2026-12-24: "can we use ctrl+a r to auto reload t-rex so we don't have exit and come back"; "sure" (window reload in v0.0.2 with `R`, server reload in v0.0.3; `r` is taken by the size mode)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, base `a8ef07c`, which has [B2c](t-rex-v0.0.2-child-b2c-vim-keys.md) (both change `keys.rs` and `session.rs`)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (it ends and starts the client inside a terminal in raw mode)

## Facts

- The server keeps the panes, their text and the layout with the focus. The client has nothing that detach and attach does not restore.
- m4, 2026-12-24, macOS 27.3, rustc of the repo: `current_exe()` of a program that starts through a symbolic link gives the path of the link, also when the shell finds it through `PATH`. `~/.local/bin/t-rex` is such a link, so the same path starts a newer version after an update. On Linux it gives the file behind the link.
- `terminal::restore()` leaves raw mode, mouse, paste mode and the second screen (`src/client/terminal.rs:18`).
- The handshake answer has `features` and no build number (`src/wire.rs`). An older server does not send new fields, and a client ignores fields that it does not know.
- One client at a time. A second one gets `another client is attached` after the handshake (`src/server/listen.rs:148`) and ends with 1. The server lets the old client go only after it has seen the end of its connection and has joined a thread, so a new client can be too early. `docs/ui-protocol.md:80` says that a client tries again; `attach::run` does not.
- `ratatui::Terminal` draws only what changed, and `mouse_capture` (`attach.rs:344`) keeps what was last switched on. Both are wrong after `restore()` in a process that goes on.
- `watch_terminal` ends the process one second after a stop signal, also while the main loop waits (`terminal.rs:54`). The input thread ends for good at the first error of `event::read()`, and nobody notices (`attach.rs:324`).
- Prefix and `R` does nothing today (`src/client/keys.rs`).

## Change

1. **Key.** Prefix, then `R` (also `r` with Shift): `Step::Reload`. It works where prefix and `d` works, and each place in `session.rs` that treats `Step::Detach` in a special way (rest of the batch, open drag of a program, question) treats `Step::Reload` the same way.
2. **Path.** At the start of `attach::run`: the first argument of the process if it has a `/`, made absolute with the folder of the start; else `current_exe()`. Saved once and used for the check and the `exec`. So a link stays a link on macOS and on Linux.
3. **Try again.** `attach::run` tries again for at most 2 seconds, every 50 ms, if the server says `another client is attached`. Then the message of today. This holds for each attach, not only after a reload.
4. **Check first.** The client starts `<path> attach --check` with no input and with both outputs read by the client while it runs, at most 4 KiB kept of each and the rest thrown away.
   - `--check` runs before the tests for a terminal and for `T_REX_PANE`. It connects, does the handshake, and ends with 0 and no output, or writes one line to stderr and ends with 1. It never starts a server and never sends another message.
   - The main loop goes on during the check: it draws, reads the server and looks at the stop signals. Keys and pastes that come in this time are dropped, and the bottom line shows `reloading`. After 3 seconds, or at a stop signal, or at the end of the client, the check is killed **and** waited for.
5. **Only if the check ends with 0:** `restore()`, then `exec` with the same path and the arguments of today; environment and folder stay.
   - If `exec` fails: set up raw mode, second screen and paste mode again, a new `Terminal` (not `terminal.clear()`: it waits for the answer to a cursor question, and the input thread takes that answer), `mouse_capture = Off`, so that the next turn of the loop switches the mouse on and draws all. Notice as in 6.
   - The input thread does not end at `Interrupted`; at each other error it sends a message, and the client ends like with a closed server, after `restore()`, with `t-rex: input closed`.
6. **Else the window stays**, with the notice `reload: <first line of stderr, else stdout, cleaned, at most 60 characters>`, or `reload: no answer`.
7. **Old server.** A constant `SERVER_REVISION: u32 = 1` in `src/server/mod.rs`, sent in the handshake answer as `"revision"`. The client compares it with its own constant after each attach. If it is missing or lower: notice `the t-rex server is older: prefix, X and a new start renew it`. A comment at the constant says: raise it with each change in `src/server/`.
8. README (reload, and when a full restart is still needed) and CHANGELOG.

## What NOT to Do

- No reload of the server, and no message to it. No pane closes, and no pane gets a key.
- Do not search `PATH` for the program, and take no path from the server or a setting.
- `PROTOCOL_VERSION` does not change. No new dependency.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | the key, tests |
| `src/client/session.rs` | `Step::Reload`, notices, tests |
| `src/client/attach.rs` | check, exec, `--check`, revision |
| `src/client/reload.rs` | new: the check and the start of the program, nothing else |
| `src/client/mod.rs` | names the new file |
| `tests/static_scan.rs` | program starts also in `client/reload.rs`, only in the two exact forms; test `reload_rule_accepts_only_the_two_starts` |
| `src/client/terminal.rs` | set up again after a failed exec |
| `src/main.rs` | argument `attach --check` |
| `src/wire.rs`, `src/server/mod.rs` | the revision |
| `tests/attach.rs`, `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | tests and text |

## Tests

Through a real terminal pair in `tests/attach.rs`. The client starts through a link in a scratch folder with a scratch socket folder; each test asserts both first. "New file" is a small script that writes its arguments, its process id and `stty -a` to a marker file and then starts the real t-rex with `exec`. So a test sees that the reload happened, on both systems.

1. `reload_keeps_the_panes`: two panes, a counter runs in one; the link changes to the new file. **The marker is there** with the process id of the client and `attach`; the pane process ids are the same, the counter went on, same layout and focus, and a typed command works. Control: without the key, no marker.
2. `reload_needs_a_good_check`: link to nothing, a program that ends with 1 and a line with escape codes, one that writes 1 MiB and ends with 1, one that hangs, one that prints a usage text and ends with 2. The window stays, the notice is clean, panes alive, the next key reaches the shell. The hanging program is gone afterwards and is no zombie.
3. `a_failed_exec_brings_the_window_back`: the program passes the check and then removes its own right to run. The full picture is there again, the mouse and paste mode are on again, a key reaches the shell.
4. `reload_leaves_a_clean_terminal`: the marker shows `icanon` and `echo` at the start of the new file, and the bytes before it switch off mouse, paste mode and second screen.
5. `a_new_window_waits_for_the_old_one`: a second client starts while one is attached, the first one ends after 300 ms: the second one is attached. If the first one stays, the message of today comes after 2 seconds.
6. `a_stop_signal_during_the_check`: hanging check, then SIGHUP: the client and the check are both gone within 2 seconds.
7. `keys_during_the_check_are_dropped`: keys typed during a check of 500 ms that fails do not reach the shell; the next key does.
8. `check_changes_nothing`: `attach --check` with an attached client, without a client and without a server: exit code, at most one line on stderr, no server started, layout and sizes unchanged, and `attach` directly after it works.
9. `old_server_is_named`: no `revision`, a lower, an equal and a higher one. Notice only for the first two.
10. Unit: prefix and `R` in each mode, with a paste behind it in the same batch, and during a drag of a program; `r` still opens the size mode; the path from the first argument (with and without `/`, relative).

**The work is finished only when all ten tests exist with these names.** `tests/attach.rs` cannot start a server in the sandbox of the worker ("server did not start"). Write the tests in the style of the file, make sure that they compile (`cargo test --no-run`), run `cargo test --lib`, `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings`, and list by name which tests could not run. The verifier runs them.

Red on the base: 1 to 4, 6, 7, 9, 10, and in 5 and 8 the parts for the new behaviour.

## Acceptance

```yaml
must:
  - id: RL-M1
    text: The prefix and R starts the installed t-rex in the same window, and all panes, the layout and the focus stay.
  - id: RL-M2
    text: If the new t-rex cannot start or cannot talk to the server, the old window stays and says why.
must_not:
  - id: RL-N1
    text: A reload closes a pane, sends it a key or starts a second server.
  - id: RL-N2
    text: The terminal stays in raw mode, or a program of a hanging check stays behind.
evidence:
  - id: RL-E1
    proves: [RL-M1, RL-M2, RL-N1, RL-N2]
    mode: offline
    intent: Tests reload a real t-rex window while a program runs in a pane. The program goes on and the panes stay. Then they put in broken versions of t-rex, and the old window must stay and say why.
    command: cargo test
  - id: RL-E2
    proves: [RL-M1]
    mode: live
    intent: I install a newer t-rex. You press Ctrl+A and R while Opus 4.8 works in its pane. You get the new version, and Opus 4.8 goes on without a break.
interface:
  - "t-rex attach: prefix and R; t-rex attach --check"
  - "t-rex-ui handshake answer: revision (new, optional)"
```
