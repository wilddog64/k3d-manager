# t-rex v0.0.2 child A2c: keys arrive whole, a paste is only text, the status row shows the command key (rev 1)

**Status:** OPEN — rev 1, 2026-12-23 (Claude); waits for the Neon and Fable reviews, then for the operator's intents
**Approval:** operator, 2026-12-23: "can you get started to write -trex A2c and have neon/fable review. send asd-ste100 intent back to me after that"
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), A2c and "Show the command key"
**Depends on:** A2b-3b (settings file and prefix key, landed there), A2e, A2b-4; t-rex@8e2b92a
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** three behaviours: whole keys; safe paste; the command text
**Risk:** medium: each key and each paste goes through this code

## Goal

1. A program in a pane gets the same bytes for a key as it gets without t-rex.
2. A paste goes to the focused pane as text. It is never a t-rex command, and it cannot end its own paste marks.
3. After a command key the status row says which key came and what it did, for example `^B |  split right` or `^B q  no command`.

## Facts (t-rex `8e2b92a`, crossterm 0.29.0, vt100 0.18.1; read on m4, 2026-12-23)

1. `src/client/keys.rs:4` `encode` loses keys. Shift+Tab, Insert and F1 to F12 give nothing. Alt is dropped, so Alt+`b` gives `b`. Ctrl+Left gives a plain Left. Ctrl+Space gives a space, and Ctrl+`\` gives `4`.
2. crossterm `src/event/sys/unix/parse.rs`: `ESC` and a key in one read is that key with ALT. So a fast Esc then `j` in vim arrives as Alt+`j`, and today the Esc is lost. Bytes `0x1c` to `0x1f` arrive as Ctrl with `4` to `7`, `0x00` as Ctrl with a space, `ESC [ Z` as `BackTab`. `0x16` arrives as Ctrl+`v` and leaves as `0x16` already.
3. Panes have `TERM=xterm-256color` (`src/server/pty.rs:138`). `infocmp -1 xterm-256color`: `kcuu1=\EOA`, `khome=\EOH`, `kend=\EOF`, `kcbt=\E[Z`, `kich1=\E[2~`, `kf1=\EOP`, `kf5=\E[15~`, `kf12=\E[24~`.
4. The server already sends `modes.application_cursor`, `application_keypad` and `bracketed_paste` in the last `screen` part and in each `rows` (`src/server/session.rs:973`, `:992`, `:2032`). `src/client/screen.rs` does not read them.
5. **Keypad:** crossterm gives the same event for a keypad digit and a normal digit, and an unknown `ESC O` key is an error. So the client cannot know that a key came from the keypad. t-rex never turns on the keypad mode of the outer terminal, thus keypad keys arrive as digits and work as digits.
6. **Paste today:** t-rex does not turn on bracketed paste, so a paste arrives as keys, and a `0x02` in it is the prefix. `Session::batch` drops `Event::Paste`. With `ESC[?2004h` (crossterm `EnableBracketedPaste`, feature on through ratatui) the paste arrives as one `Event::Paste(String)`, made with `from_utf8_lossy`.
7. **The parent plan is wrong on one point.** It says to remove each byte `0x9b`. That byte is part of 643 of the 20,992 characters from U+4E00 to U+9FFF: `電` is `e9 9b bb`, also `雲`, `雪`, `難`. A single `0x9b` byte cannot be in a `String`. So the client removes the **characters** U+001B and U+009B, never bytes.
8. The server queue for one pane holds 16 inputs of at most 65,536 bytes (`src/server/session.rs:676`, `:1731`); when it is full, an input is dropped (`:1740`). So a very large paste can lose a part, also its end mark.
9. `src/client/attach.rs` takes a notice away after 3 seconds. `src/client/terminal.rs:18` `restore` is the only place that gives the terminal back.

## Change

### 1. Whole keys

`encode(k, application_cursor)`. `Keys` holds the cursor mode, and `Session` sets it from the focused pane before each key, because the focus can change inside a batch. No signature of `Keys::next` changes.

| Key | Bytes |
|---|---|
| Up Down Right Left Home End, no modifier | `ESC [ A B C D H F`; with application cursor `ESC O` and the same letter |
| the same with Shift, Alt or Ctrl | `ESC [ 1 ; m` and the letter, in both modes; m = 1 + Shift 1 + Alt 2 + Ctrl 4 |
| Insert Delete PageUp PageDown | `ESC [ n ~`, n = 2 3 5 6; with a modifier `ESC [ n ; m ~` |
| F1 to F4 | `ESC O P Q R S`; with a modifier `ESC [ 1 ; m P Q R S` |
| F5 to F12 | n = 15 17 18 19 20 21 23 24, as Insert |
| Shift+Tab (`BackTab`) | `ESC [ Z` |
| Ctrl+Space; Ctrl with `4` `5` `6` `7` | `0x00`; `0x1c` `0x1d` `0x1e` `0x1f` |
| Alt with a character, Enter, Tab or Backspace | `ESC`, then the bytes of the key without Alt (Ctrl+Alt+`a`: `1b 01`) |
| all others | as today |

`Screen` gets `application_cursor` and `bracketed_paste`, read from `modes` in the last `screen` part and in `rows`; a missing value is `false`. The keypad mode is not used (fact 5); `docs/ui-protocol.md` says why.
The rules for the prefix and for Ctrl+H/J/K/L do not change.

### 2. Safe paste

1. `attach.rs` turns on bracketed paste right after the alternate screen. `restore` turns it off before it leaves the alternate screen.
2. `clean_paste` removes each U+001B and U+009B. All other characters stay, also tabs and line ends. It is used in each case, with or without marks.
3. If the focused pane has `bracketed_paste`, the client sends `ESC[200~`, the text, `ESC[201~`. An empty paste sends the two marks. If not, the client sends only the text, and nothing for an empty text.
4. A paste keeps its place among the keys of its batch. It is never a command: after the prefix, the prefix ends and the paste goes to the pane. A question closes with no action, and that paste and the later events of its batch are dropped, as with a key today. After `x` or `X` in the same batch, nothing closes and the paste is dropped, as today.
5. A paste with more than 524,288 bytes after `clean_paste` is not sent, not even a part. Notice: `paste too large (over 512 KiB)`. This is half of the queue of fact 8.
6. When all panes ended (`ended`), a paste does nothing.

### 3. The command text

1. After the prefix and one key, the status row gets the key and the result, after the pane count and before a notice: `t-rex   2 panes  ^B |  split right`.
2. Key names: a printable character as it is; Ctrl as `^H`; Alt as `Alt+x`; `Left`, `Enter`, `Esc`, `F5` and so on by name; a control or invisible character (`sanitize::is_invisible`) as `?`. The prefix is `^` and its letter in capital.
3. Results:

| Key | Result |
|---|---|
| split | `split right`, `split below`; while a split waits `wait, a pane is opening`; no room: no result, the notice `no room to split` tells it |
| move | `focus left` `focus down` `focus up` `focus right`; no pane there: `no pane there` |
| `z` | `zoom on`, `zoom off`; one pane: `only one pane` |
| `x`, `X` | `close pane`, `close all`; with a question the question is shown instead, and after another answer than `y` or `a`: `not closed`; keys after it in its batch: `not closed` |
| prefix twice, Ctrl+H/J/K/L | `sent to the pane` |
| `d` | none, t-rex leaves |
| any other | `no command` |

4. The text goes after 3 seconds, as a notice does, or at the next prefix. It has its own timer and does not change `notice`.
5. Only the one key after the prefix is shown. A key that goes to a pane without the prefix, a paste, and Ctrl+H/J/K/L without the prefix are never shown. Nothing is written to a file or to stderr.

### 4. Docs

`README.md`: the command text, paste, the 512 KiB limit. `docs/ui-protocol.md`: how the client uses `modes`. `CHANGELOG.md`: one line for each behaviour.

## Known limits (write them in `README.md`)

- An outer terminal that does not remove `ESC[201~` from the clipboard ends the paste early; the rest arrives as keys. t-rex cannot see the difference. This is the same without t-rex.
- When a program changed its mode less than one screen update ago, one key or paste can use the old mode.
- When a pane does not read for a long time, its queue can be full and a paste can still lose a part (as today).

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | `encode`, cursor mode, key names |
| `src/client/screen.rs` | two modes |
| `src/client/session.rs` | cursor mode per key, paste, command text |
| `src/client/attach.rs` | bracketed paste on, timer of the command text |
| `src/client/terminal.rs` | bracketed paste off |
| `src/client/widget.rs` | only if the row needs it |
| `tests/attach.rs`, `tests/fixtures/show-bytes.pl` (new) | tests 3, 8, 9, 12 |
| `README.md`, `CHANGELOG.md`, `docs/ui-protocol.md` | point 4 |

Landed tests that change, and no others:
- `keys.rs` `maps_keys`, `every_control_letter_maps_to_control_byte`: the new argument, `false`. `other_prefix`: Ctrl+Alt+`a` without the prefix is now `1b 01`.
- `session.rs` `zoom_fills_the_area_and_comes_back`: the whole status text now ends with `  ^B z  zoom on`.
- `tests/attach.rs` `idle_client_does_not_draw`: wait until `split right` is gone before the second silent time, else the 3-second timer draws in it.

## New tests (each by this name)

`src/client/keys.rs`: 1. `keys_table` — each row of the table in both cursor modes, each modifier alone and all three together, and `0x16`.
`src/client/session.rs`: 2. `cursor_mode_is_of_the_focused_pane` — pane 1 on, pane 2 off; one batch `[Up, prefix, l, Up]` gives two different forms; the mode comes once by `screen` (only at its last part) and once by `rows`, and goes off again.
4. `clean_paste_table` — `ESC[201~`, `ESC[ESC[201~201~`, U+009B forms, only `ESC`; `電雲雪難`, tab, CR and LF stay the same.
5. `paste_is_marked_only_when_the_pane_asks` — on, off, empty; two panes with different modes.
6. `paste_is_never_a_command` — after the prefix, pastes `x`, `d` and `0x02`; in a question, pastes `y` and `a`; `[key, paste, key]` keeps its order; `[prefix, x, paste]` closes nothing with the question on and off; after the last pane ended nothing is sent.
7. `paste_limit` — 524,288 bytes: sent whole, at most 9 steps; one more: no step, the notice. The size counts after `clean_paste`.
10. `command_text_table` — each row of the result table, prefix `ctrl+a` too, `Alt+x`, U+202E as `?`.
11. `keys_for_a_pane_are_never_shown` — normal keys, keys in one batch after a command, a paste, Ctrl+H without the prefix: not in `status_text`. First a control: `^B q  no command` is shown.
`tests/attach.rs`, with `show-bytes.pl` (raw mode, prints the hex of each read as `GOT_<hex>`; it turns on `?1h` and `?2004h` when its argument asks): 3. `keys_reach_the_program_whole` — Shift+Tab, Alt+`b`, `0x16`, `0x00`, Ctrl+Left, F5, and Up in both modes.
8. `paste_reaches_the_program` — the outer terminal gets `ESC[?2004h`; a paste with a line end and `電` arrives with marks when the program asked, without marks when it did not; an inner `ESC` is gone.
9. `bracketed_paste_is_turned_off` — detach, SIGTERM and the test panic: `ESC[?2004l` comes, and before `ESC[?1049l`.
12. `command_text_shows_and_goes` — `^B q  no command` shows, and is gone after 3 to 6 seconds with no key.
The worker cannot run `tests/attach.rs` in its sandbox; Claude runs it.

**Before you finish:** run each name alone (for `tests/attach.rs`: `--no-run`) and list each name with its result. The task is not finished while one name is missing. `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo deny check` are green.

## Mutants (Claude, one at a time)

1. Cursor mode always off; always on. 2. Cursor mode of the first pane of the batch. 3. Alt dropped. 4. `BackTab` gives nothing. 5. A modified arrow uses `ESC O`. 6. `clean_paste` removes `ESC` only. 7. `clean_paste` removes the byte `0x9b`. 8. Marks always; marks never. 9. The paste goes through `Keys`. 10. A paste answers a question. 11. No limit; the limit cuts the paste instead of refusing it. 12. `restore` leaves bracketed paste on. 13. Each key is shown, not only the one after the prefix. 14. The text never goes. 15. Always the name of the command, also when nothing happened.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `modes` in `screen` and `rows` | writer `src/server/session.rs:973`, `:992`, `:1941`; no reader in the client | reader `src/client/screen.rs`; no change in the server |
| `input` | writer `src/client/session.rs` `input_steps`; reader `src/server/session.rs:1712` | same form; a paste uses it too |
| outer terminal modes | `src/client/attach.rs`, `src/client/terminal.rs` | bracketed paste added to both |
| `status_text` | `src/client/widget.rs:161`; tests | command text in the middle |

## What NOT to do

- No change under `src/server/`, no new protocol message, no new crate, no `unsafe`.
- Do not bind Ctrl+V. Do not turn on the keypad mode or keyboard enhancement flags of the outer terminal.
- Do not log or save a key or a paste.
- Do not build copy mode, scroll back or a settings key for the command text.

## Acceptance

```yaml
must:
  - id: KP-M1
    text: Each key of the table reaches the program in the focused pane with the bytes of the table, in the cursor mode of that pane.
  - id: KP-M2
    text: A paste reaches the focused pane as text, with paste marks when the program asked for them.
  - id: KP-M3
    text: The status row shows the key after the prefix and what it did, for 3 seconds or until the next prefix.
must_not:
  - id: KP-N1
    text: A paste runs a t-rex command, answers a question, or carries ESC or U+009B to a program.   # tests 4, 6, 8
  - id: KP-N2
    text: A paste changes Chinese text.   # tests 4, 8
  - id: KP-N3
    text: The status row shows a key that is not the one key after the prefix.   # test 11
  - id: KP-N4
    text: The outer terminal keeps bracketed paste on after t-rex leaves.   # test 9
evidence:
  - id: KP-E1
    proves: [KP-M1]
    mode: offline
    intent: "Claude shows with a real program in a pane that Shift+Tab, Alt keys, Ctrl+arrow keys and function keys arrive complete."
  - id: KP-E2
    proves: [KP-M2, KP-N1, KP-N2, KP-N4]
    mode: offline
    intent: "Claude shows that a paste is only text: it cannot start a t-rex command or close a pane, Chinese text stays correct, and a paste over 512 KiB is refused with a message."
  - id: KP-E3
    proves: [KP-M3, KP-N3]
    mode: offline
    intent: "Claude shows that the status row names the command key and its result for 3 seconds, and never shows a key that you type into a program."
  - id: KP-E4
    proves: [KP-M1, KP-M2, KP-M3]
    mode: live
    intent: "You use t-rex on your Mac: Shift+Tab changes the mode in Claude Code, a paste of some lines waits for your Enter in the shell, and Ctrl+B q shows 'no command'."
interface:
  - "t-rex attach"
  - "docs/ui-protocol.md (modes)"
```
