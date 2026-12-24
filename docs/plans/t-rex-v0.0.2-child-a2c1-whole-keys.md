# t-rex v0.0.2 child A2c-1: each key arrives whole (rev 2)

**Status:** LANDED — t-rex `51e6e50`, offline tested 2026-12-23; KY-E2 passed live 2026-12-23 (operator, m4: Shift+Tab changed the mode of Claude Code from manual to auto in a pane)
**Approval:** operator, 2026-12-23: "can you get started to write -trex A2c and have neon/fable review. send asd-ste100 intent back to me after that"
**Intent approval words:** "yes" (operator, 2026-12-23, to the approval card for t-rex A2c: KY-E1, KY-E2, PS-E1, PS-E2, CK-E1, CK-E2)
**Intent approved:** operator, 2026-12-23
**Parent:** [`t-rex-v0.0.2-child-a2c-keys-paste-command-text.md`](t-rex-v0.0.2-child-a2c-keys-paste-command-text.md)
**Depends on:** A2b-3b, A2e, A2b-4 (landed); t-rex@8e2b92a
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** one behaviour
**Risk:** medium: each key goes through this code

## Goal

A program in a pane gets the same bytes for a key as it gets without t-rex.

## Facts (t-rex `8e2b92a`, crossterm 0.29.0, vt100 0.18.1; read on m4, 2026-12-23)

1. `src/client/keys.rs:4` `encode` loses keys. Shift+Tab, Insert and F1 to F12 give nothing. Alt is dropped, so Alt+`b` gives `b`. Ctrl+Left gives a plain Left. Ctrl+Space gives a space, and Ctrl+`\` gives `4`.
2. crossterm `src/event/sys/unix/parse.rs`: `ESC` and a key in one read is that key with ALT. So a fast Esc then `j` in vim arrives as Alt+`j`, and today the Esc is lost. Bytes `0x1c` to `0x1f` arrive as Ctrl with `4` to `7`, `0x00` as Ctrl with a space, `ESC [ Z` as `BackTab`. `0x16` arrives as Ctrl+`v` and leaves as `0x16` already.
3. Panes have `TERM=xterm-256color` (`src/server/pty.rs:138`). `infocmp -1 xterm-256color`: `kcuu1=\EOA`, `khome=\EOH`, `kend=\EOF`, `kcbt=\E[Z`, `kich1=\E[2~`, `kf1=\EOP`, `kf5=\E[15~`, `kf12=\E[24~`.
4. The server already sends `modes.application_cursor`, `application_keypad` and `bracketed_paste` in `screen` and `rows` (`src/server/session.rs:973`, `:992`, `:1941`, `:1967`). `src/client/screen.rs` does not read them.
5. **Keypad:** crossterm gives the same event for a keypad digit and a normal digit, and an unknown `ESC O` key is an error. So the client cannot know that a key came from the keypad. t-rex never turns on the keypad mode of the outer terminal, thus keypad keys arrive as digits and work as digits.
6. Three places in `keys.rs` look at Ctrl+H/J/K/L without a look at Alt: `Alone::next` (`:55`), after the prefix (`:86`), and the move without the prefix (`:130`). So a fast Esc then Ctrl+H in vim moves the focus.
7. crossterm gives one name to two keys above F12 (`parse.rs:650`: `ESC[25~` and `ESC[28~` are both F13). So F13 and higher cannot be sent correctly.

## Change

1. `encode(k, application_cursor)`. `Keys` holds the cursor mode, and `Session` sets it from the focused pane before each key, because the focus can change inside a batch. The signature of `Keys::next` does not change.

| Key | Bytes |
|---|---|
| Up Down Right Left Home End, no modifier | `ESC [` and `A B C D H F`; with application cursor `ESC O` and the same letter |
| the same with Shift, Alt or Ctrl | `ESC [ 1 ; m` and the letter, in both modes; m = 1 + Shift 1 + Alt 2 + Ctrl 4 |
| Insert Delete PageUp PageDown | `ESC [ n ~`, n = 2 3 5 6; with a modifier `ESC [ n ; m ~` |
| F1 to F4 | `ESC O` and `P Q R S`; with a modifier `ESC [ 1 ; m` and the letter |
| F5 to F12 | n = 15 17 18 19 20 21 23 24, as Insert |
| Shift+Tab (`BackTab`) | `ESC [ Z` |
| Ctrl+Space; Ctrl with `4` `5` `6` `7` | `0x00`; `0x1c` `0x1d` `0x1e` `0x1f` |
| Alt with a character, Enter, Tab or Backspace | `ESC`, then the bytes of the key without Alt (Ctrl+Alt+`a`: `1b 01`) |
| all others, also F13 and higher | as today |

2. `!alt` in the three places of fact 6. Then Ctrl+Alt+H/J/K/L without the prefix goes to the pane (`1b 08`, `1b 0a`, `1b 0b`, `1b 0c`), and after the prefix it is `Nothing`. The other rules of the prefix and of Ctrl+H/J/K/L do not change.
3. `Screen` gets `application_cursor`, read from `modes` in the last `screen` part and in `rows`; a missing value is `false`.
4. `docs/ui-protocol.md`: how the client uses `application_cursor`, and why it does not use the keypad mode. `CHANGELOG.md`: one line. `README.md`, "Known limits": F13 and higher are not sent; when Esc and `O`, or Esc and `[`, and one more key arrive in one read, crossterm can lose them; when a program changed its mode less than one screen update ago, a key can use the old mode.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | `encode`, cursor mode, `!alt` |
| `src/client/screen.rs` | `application_cursor` |
| `src/client/session.rs` | sets the cursor mode for each key |
| `tests/attach.rs`, `tests/fixtures/show-bytes.pl` (new) | test 4 |
| `README.md`, `CHANGELOG.md`, `docs/ui-protocol.md` | point 4 |

Landed tests that change, and no others: `keys.rs` `maps_keys` and `every_control_letter_maps_to_control_byte` (the new argument, `false`); `other_prefix` (Ctrl+Alt+`a` without the prefix is now `1b 01`).

## New tests (each by this name)

`src/client/keys.rs`: 1. `keys_table` — each row of the table in both cursor modes, each modifier alone and all three together; also `0x16`, Ctrl+Alt+Space `1b 00`, Ctrl+Alt+`4` `1b 1c`, Alt+Shift+`a` `1b 41`, F13 nothing.
2. `alt_is_not_a_move` — two panes, `alone` true: Ctrl+Alt+H/J/K/L is sent; after the prefix it is `Nothing`. Control: Ctrl+H moves.
`src/client/session.rs`: 3. `cursor_mode_is_of_the_focused_pane` — pane 1 on, pane 2 off; one batch `[Up, prefix, l, Up]` gives two different forms; the mode comes once by `screen` (only at its last part) and once by `rows`, and goes off again.
`tests/attach.rs`: 4. `keys_reach_the_program_whole` — with `show-bytes.pl`: Shift+Tab, Alt+`b`, `0x16`, `0x00`, Ctrl+Left, F5, and Up in both modes.
`show-bytes.pl` sets raw input but leaves output processing on, turns on `?1h` or `?2004h` when its argument asks, prints `READY`, then collects all bytes and prints the whole hex text after each read as `GOT_<hex>`. So a read that is split in two does not break a test.

**Before you finish:** run each name alone (for `tests/attach.rs`: `--no-run`; the worker cannot run it in its sandbox, Claude runs it) and list each name with its result. The task is not finished while one name is missing. `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo deny check` are green.

## Mutants (Claude, one at a time)

1. Cursor mode always off; always on. 2. Cursor mode of the first pane of the batch. 3. Alt dropped. 4. `BackTab` gives nothing. 5. A modified arrow uses `ESC O`. 6. `!alt` left out, each of the three places. 7. The mode is read before the last `screen` part.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `modes` in `screen` and `rows` | writer `src/server/session.rs:973`, `:992`, `:1941`, `:1967`; no reader in the client | reader `src/client/screen.rs` |
| `input` | writer `src/client/session.rs` `input_steps`; reader `src/server/session.rs:1712` | same form |

## What NOT to do

- No change under `src/server/`, no new protocol message, no new crate, no `unsafe`, no change in `tests/static_scan.rs`.
- Do not write the word `Command` in a file under `src/client/`, also not in a name or a comment: `tests/static_scan.rs:76` refuses it.
- Do not bind Ctrl+V. Do not turn on the keypad mode or keyboard enhancement flags of the outer terminal.
- Do not log or save a key or a paste.
- Do not build the paste or the text of the status row: parts A2c-2 and A2c-3.

## Acceptance

```yaml
must:
  - id: KY-M1
    text: Each key of the table reaches the program in the focused pane with the bytes of the table, in the cursor mode of that pane.
must_not:
  - id: KY-N1
    text: A key with Alt moves the focus or loses its Alt.   # tests 1, 2, 4
evidence:
  - id: KY-E1
    proves: [KY-M1, KY-N1]
    mode: offline
    intent: "Claude starts a real program in a pane and sends keys to it. Shift+Tab, Alt keys, Ctrl+arrow keys and F1 to F12 arrive complete."
  - id: KY-E2
    proves: [KY-M1]
    mode: live
    intent: "You start Claude Code in a pane of t-rex and push Shift+Tab. The mode of Claude Code changes."
interface:
  - "t-rex attach"
  - "docs/ui-protocol.md (modes.application_cursor)"
```
