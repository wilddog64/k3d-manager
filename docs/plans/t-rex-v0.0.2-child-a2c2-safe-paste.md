# t-rex v0.0.2 child A2c-2: a paste is only text (rev 2)

**Status:** LANDED — t-rex `442d51f`, offline tested 2026-12-23 (399 tests, 16 of 17 mutants red, the other one is blocked a second time in `Session::batch`); PS-E2 passed live 2026-12-23 (operator, m4: three pasted lines stayed one block at the zsh prompt)
**Approval:** operator, 2026-12-23: "can you get started to write -trex A2c and have neon/fable review. send asd-ste100 intent back to me after that"
**Intent approval words:** "yes" (operator, 2026-12-23, to the approval card for t-rex A2c: KY-E1, KY-E2, PS-E1, PS-E2, CK-E1, CK-E2)
**Intent approved:** operator, 2026-12-23
**Parent:** [`t-rex-v0.0.2-child-a2c-keys-paste-command-text.md`](t-rex-v0.0.2-child-a2c-keys-paste-command-text.md)
**Depends on:** A2c-1 (`show-bytes.pl`, `modes` in `Screen`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** one behaviour
**Risk:** medium: a paste can hold text from another person

## Goal

A paste goes to the focused pane as text. It is never a t-rex command, and it cannot end its own paste marks.

## Facts (t-rex `8e2b92a`, crossterm 0.29.0; read on m4, 2026-12-23)

1. t-rex does not turn on bracketed paste, so a paste arrives as keys, and a `0x02` in it is the prefix. With `ESC[?2004h` (crossterm `EnableBracketedPaste`, on by default in crossterm) the paste arrives as one `Event::Paste(String)`, made with `from_utf8_lossy`. `Session::batch` drops `Event::Paste` today (`src/client/session.rs:412`).
2. **Remove characters, not bytes.** The byte `0x9b` is part of 643 of the 20,992 characters from U+4E00 to U+9FFF: `電` is `e9 9b bb`, also `雲`, `雪`, `難`. A single `0x9b` byte cannot be in a `String`.
3. The server queue for one pane holds 16 inputs of at most 65,536 bytes (`src/server/session.rs:676`, `:1731`); when it is full, an input is dropped (`:1741`).
4. `attach.rs:389-399` makes `single` from the key events only. So `[y, paste]` counts as one single key, and `y` would answer a question (`session.rs:192`). `[Ctrl+H, paste]` would move the focus first.
5. After `[prefix, x]` with the question turned off, `input_inner` closes nothing when more events follow, but `batch` does not know it (`session.rs:253`, `:405`).
6. `src/client/terminal.rs:18` `restore` is the only place that gives the terminal back.

## Change

1. `attach.rs` turns on bracketed paste right after the alternate screen. `restore` turns it off before it leaves the alternate screen.
2. `clean_paste` removes each U+001B and U+009B. All other characters stay, also tabs and line ends. It is used in each case, with or without marks.
3. If the focused pane has `bracketed_paste` (new in `Screen`, read as `application_cursor` is), the client makes **one** buffer of `ESC[200~`, the text and `ESC[201~`, and gives it to `input_steps` once. An empty paste sends the two marks. If not, the buffer is only the text, and an empty text sends nothing.
4. **A batch that holds a paste is never `single`**: not in `attach.rs`, and not in `Session::batch`, whatever the caller says. So a key of that batch does not answer a question and Ctrl+H/J/K/L in it goes to the pane.
5. A paste keeps its place among the keys and resizes of its batch, and goes to the pane that has the focus at that place:
   - After the prefix: the prefix ends, the row is drawn again, and the paste goes to the pane. `Keys` gets a function for this. This is also true for a paste that is too large.
   - A question is open: it closes with no action, and that paste and the later events of the batch are dropped, as with a key today.
   - After `x` or `X` in the same batch, also with a resize between them, and with the question on or off: nothing closes, no question stays, and the paste and the later events are dropped. `input_inner` tells `batch` that a close key came.
   - After `d` in the same batch: t-rex leaves, and the paste is dropped.
   - All panes ended (`ended`): the paste does nothing and gives no notice; a later prefix `d` in the batch still works.
6. **Limit:** the text after `clean_paste` is at most 524,276 bytes. With its marks that is 524,288 bytes, 8 inputs, half of the queue. A longer paste is not sent, not even a part. Notice: `paste too large (over 512 KiB)`.
7. `README.md`: paste, the limit, and "Known limits" below. `docs/ui-protocol.md`: how the client uses `bracketed_paste`. `CHANGELOG.md`: one line.

## Known limits (write them in `README.md`)

- An outer terminal without bracketed paste sends a paste as keys, as today. Then a paste can hold the prefix.
- An outer terminal that does not remove `ESC[201~` from the clipboard ends the paste early; the rest arrives as keys.
- A paste over 65,524 bytes goes in more than one part. If the pane does not read and its queue is full, a part can be lost, also the start mark. Then the shell can run lines of the rest. A shorter paste arrives whole or not at all.
- When a program changed its mode less than one screen update ago, a paste can use the old mode.

## Files

| File | Change |
|---|---|
| `src/client/screen.rs` | `bracketed_paste` |
| `src/client/session.rs` | `clean_paste`, paste in `batch`, limit |
| `src/client/keys.rs` | a function that ends the prefix |
| `src/client/attach.rs` | bracketed paste on; `single` |
| `src/client/terminal.rs` | bracketed paste off |
| `tests/attach.rs` | tests 5, 6 |
| `README.md`, `CHANGELOG.md`, `docs/ui-protocol.md` | point 7 |

No landed test changes. `question_off_closes_only_as_the_last_key` (`session.rs:1357`, holds a paste after `x`) must stay green unchanged.

## New tests (each by this name)

`src/client/session.rs`: 1. `clean_paste_table` — `ESC[201~`, `ESC[ESC[201~201~`, U+009B forms, only `ESC`; `電雲雪難`, tab, CR and LF stay the same.
2. `paste_is_marked_only_when_the_pane_asks` — on, off, empty; two panes with different modes; one `input` for a short paste.
3. `paste_is_never_a_command` — each line of Change 5; in a question, pastes `y` and `a`; `[y, paste]` and `[a, paste]` with `single` true: no close, nothing saved; `[Ctrl+H, paste]` with two panes: no move; `[prefix, x, resize, paste]` with the question on and off; `[prefix, too large]` and then `d`: `d` goes to the pane; `[key, paste, key]` keeps its order.
4. `paste_limit` — 524,276 bytes: whole, at most 8 inputs; one more: no input, the notice. The size counts after `clean_paste`.
`tests/attach.rs`: 5. `paste_reaches_the_program` — the test acts as a real terminal: it puts marks around a paste only after it saw `ESC[?2004h` from t-rex, else it sends the bytes raw. Pastes: `0x02` `d` and text (t-rex stays, all of it arrives); two lines with `電`, an inner `ESC` and U+009B (gone at the program); once with a program that asked for marks and once without. **On the code before this part, the first paste detaches t-rex: red for the right reason.**
6. `bracketed_paste_is_turned_off` — detach, SIGTERM and the test panic: `ESC[?2004l` comes, and before `ESC[?1049l`.

**Tests 5 and 6 drive t-rex:** use `Harness::start`, `parser`, `wait_prompt`, `wait_picture` and `settle`, as `keys_reach_the_program_whole` does (`tests/attach.rs`, landed in A2c-1). A test that does not start t-rex, or sends it nothing, does not count. If you cannot write a point of a test, say so in your report.

**Before you finish:** run each name alone (for `tests/attach.rs`: `--no-run`; the worker cannot run it in its sandbox, Claude runs it) and list each name with its result. The task is not finished while one name is missing. `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo deny check` are green.

**Red before the change:** tests 5 and 6 with the real program. Tests 1 to 4 look at new code; a paste is dropped today, so mutants prove them.

## Mutants (Claude, one at a time)

1. `clean_paste` removes `ESC` only. 2. It removes the byte `0x9b`. 3. Marks always; marks never. 4. The paste goes through `Keys`. 5. `single` as today, in `attach.rs` and in `batch`. 6. A paste answers a question. 7. No signal after `x` with the question off. 8. No limit; the limit cuts the paste. 9. Marks in inputs of their own. 10. `restore` leaves bracketed paste on. 11. The prefix stays after a paste.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `modes.bracketed_paste` | writer `src/server/session.rs:973`, `:992`, `:1941`, `:1967` | reader `src/client/screen.rs` |
| `input` | writer `src/client/session.rs` `input_steps`; reader `src/server/session.rs:1712` | same form; a paste uses it too |
| outer terminal modes | `src/client/attach.rs`, `src/client/terminal.rs` | bracketed paste in both |

## What NOT to do

- No change under `src/server/`, no new protocol message, no new crate, no `unsafe`, no change in `tests/static_scan.rs`.
- Do not write the word `Command` in a file under `src/client/`, also not in a name or a comment: `tests/static_scan.rs:76` refuses it.
- Do not bind Ctrl+V. Do not turn on the keypad mode or keyboard enhancement flags of the outer terminal.
- Do not log or save a key or a paste.
- Do not build copy mode or scroll back.

## Acceptance

```yaml
must:
  - id: PS-M1
    text: A paste reaches the focused pane as text, with paste marks when the program asked for them.
must_not:
  - id: PS-N1
    text: A paste, or a key in the same batch, runs a t-rex command or answers a question because of the paste; or a paste carries ESC or U+009B to a program.   # tests 1, 3, 5
  - id: PS-N2
    text: A paste changes Chinese text.   # tests 1, 5; mutant 2
  - id: PS-N3
    text: The outer terminal keeps bracketed paste on after t-rex leaves.   # test 6
evidence:
  - id: PS-E1
    proves: [PS-M1, PS-N1, PS-N2, PS-N3]
    mode: offline
    intent: "Claude pastes text with a t-rex command in it. The command does not run, no pane closes, and Chinese text stays correct. t-rex refuses a paste over 512 KiB and shows a message."
  - id: PS-E2
    proves: [PS-M1]
    mode: live
    intent: "You paste three lines at the shell prompt in t-rex. The lines stay at the prompt, and no line runs before you push Enter."
interface:
  - "t-rex attach"
  - "docs/ui-protocol.md (modes.bracketed_paste)"
```
