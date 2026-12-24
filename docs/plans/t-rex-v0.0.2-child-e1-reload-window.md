# t-rex v0.0.2 child E1: reload the window with the prefix and R

**Status:** SPEC, 2026-12-24 (Claude); blind review, then Luna after B2c
**Intent approved:** operator, 2026-12-24
**Approval words:** "yes" (to "Do you approve these four checks, so that Luna can build the new keys and the window reload in t-rex?", VK-E1, VK-E2, RL-E1, RL-E2)
**Asked by:** operator, 2026-12-24: "can we use ctrl+a r to auto reload t-rex so we don't have exit and come back"; "sure" (window reload in v0.0.2 with `R`, server reload in v0.0.3; `r` is taken by the size mode)
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`, after [B2c](t-rex-v0.0.2-child-b2c-vim-keys.md) (both change `keys.rs` and `session.rs`)
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** medium (it ends and starts the client inside a terminal in raw mode)

## Facts

- The server keeps the panes, their text and the layout with the focus. The client has nothing that detach and attach does not restore.
- m4, 2026-12-24, macOS 27.3, rustc of the repo: `current_exe()` of a program that starts through a symbolic link gives the path of the link, also when the shell finds it through `PATH`. `~/.local/bin/t-rex` is such a link, so the same path starts a newer version after an update. On Linux it gives the file behind the link; there a reload starts the same file again.
- `terminal::restore()` leaves raw mode, mouse, paste mode and the second screen (`src/client/terminal.rs:18`).
- The handshake answer has `features` and no build number (`src/wire.rs`). An older server does not send new fields, and a client ignores fields that it does not know.
- Prefix and `R` does nothing today (`src/client/keys.rs`).

## Change

1. Prefix, then `R` (also `r` with Shift): `Step::Reload`. It works in each state in which prefix and `d` works, and it ends a mode like prefix and `d` does.
2. **Check first.** The client starts the program at its own path, saved at the start of the client, with `attach --check`: it connects, does the handshake, prints nothing and ends with 0, or prints one line and ends with 1. It never starts a server, never opens the terminal and never sends a further message. At most 3 seconds, then it is stopped.
3. **Only if the check ends with 0:** `restore()`, then replace the process (`exec`) with the same path and the same arguments; environment and folder stay. If `exec` itself fails, set up the terminal again and show the notice.
4. **Else the window stays as it is**, with the notice `reload: <first line, cleaned, at most 60 characters>`, or `reload: no answer`.
5. **Old server.** A constant `SERVER_REVISION: u32 = 1` in `src/server/mod.rs`, sent in the handshake answer as `"revision"`. The client compares it with its own constant after each attach. If it is missing or lower: notice `the t-rex server is older: prefix, X and a new start renew it`. A comment at the constant says: raise it with each change in `src/server/`.
6. README (reload, and when a full restart is still needed) and CHANGELOG.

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
| `src/client/terminal.rs` | set up again after a failed exec |
| `src/main.rs` | argument `attach --check` |
| `src/wire.rs`, `src/server/mod.rs` | the revision |
| `tests/attach.rs`, `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | tests and text |

## Tests (each red on the base)

Through a real terminal pair in `tests/attach.rs`. The client starts through a link in a scratch folder with a scratch socket folder; each test asserts both first.

1. `reload_keeps_the_panes`: two panes, a counter runs in one. After the reload: same process id of the client, same pane process ids, the counter went on, same layout and focus, and a typed command works.
2. `reload_starts_the_new_file`: the link changes to a copy with another content; after the reload the client runs the new file (its open text file, read from the system).
3. `reload_needs_a_good_check`: link to nothing, a program that ends with 1 and a line with escape codes, one that hangs, one without `--check`. Window stays, notice clean, panes alive, next key reaches the shell; the hanging program is stopped.
4. `reload_leaves_a_clean_terminal`: bytes between the two pictures switch off mouse, paste mode and second screen, and the terminal is not in raw mode at the moment of `exec`.
5. `check_changes_nothing`: `attach --check` with and without a server: exit code, one line at most, no server started, layout and sizes of an attached client unchanged.
6. `old_server_is_named`: no `revision`, a lower, an equal and a higher one. Notice only for the first two.
7. Unit: prefix and `R` in each mode, and `r` still opens the size mode.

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
