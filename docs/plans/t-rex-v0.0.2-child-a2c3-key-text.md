# t-rex v0.0.2 child A2c-3: the status row shows the command key (rev 2)

**Status:** LANDED — t-rex `bf7fcb7`, offline tested 2026-12-23 (all 14 mutants red); `widget.rs` test `draw_zoomed_has_no_border_and_says_so` changed too, a gap of this spec (the row now shows `^B z`); CK-E2 passed live 2026-12-23 (operator, prefix ctrl+a)
**Approval:** operator, 2026-12-23: "can you get started to write -trex A2c and have neon/fable review. send asd-ste100 intent back to me after that"
**Intent approval words:** "yes" (operator, 2026-12-23, to the approval card for t-rex A2c: KY-E1, KY-E2, PS-E1, PS-E2, CK-E1, CK-E2)
**Intent approved:** operator, 2026-12-23
**Parent:** [`t-rex-v0.0.2-child-a2c-keys-paste-command-text.md`](t-rex-v0.0.2-child-a2c-keys-paste-command-text.md)
**Depends on:** A2c-1 and A2c-2
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** one behaviour
**Risk:** low: text in the status row

## Goal

After a command key the status row says which key came and what it did, for example `^B |  split right` or `^B q  no command`. Operator, 2026-12-21: "I suggest satus bar can show shotcut key press so we know what happen easy to debug and show you".

## Facts (t-rex `8e2b92a`; read on m4, 2026-12-23)

1. `src/client/session.rs:606` `status_text` gives the row; a question goes before all else. `src/client/widget.rs:161-200` draws it; a notice alone is drawn when the row is too short.
2. `src/client/attach.rs:414-420` takes a notice away after 3 seconds and starts again when `notice_id` changes.
3. `session.rs:242`: `X` with one pane and no waiting split is the question for one pane.
4. `widget.rs` draws `status_text` without `safe_cell`, so the text itself must be safe.

## Change

1. After the prefix and one key, the row gets the key and the result, after the pane count and before a notice: `t-rex   2 panes  ^B |  split right`.
2. **Key names:** a printable character as it is; Ctrl as `^H`, `^Space`; Alt as `Alt+x`; both as `Alt+^X`; `Left`, `Enter`, `Esc`, `Tab`, `F5` and so on by name. A control or invisible character (`char::is_control`, `sanitize::is_invisible`) is `?`, also after `Alt+`. The prefix is `^` and its letter in capital.
3. **Results:**

| Key | Result |
|---|---|
| split | `split right`, `split below`; while a split waits `wait, a pane is opening`; no room: only `^B |`, and the notice `no room to split` after it |
| move | `focus left` `focus down` `focus up` `focus right`; no pane there: `no pane there` |
| `z` | `zoom on`, `zoom off`; one pane: `only one pane` |
| `x`, `X`, closed | `close pane`; `close all` when the question for all applies. `X` with one pane is `close pane` (fact 3) |
| `x`, `X`, not closed | `not closed`: another answer than `y` or `a`, or more events (a key or a paste) after it in its batch |
| prefix twice, Ctrl+H/J/K/L | `sent to the pane` |
| `d` | none, t-rex leaves |
| any other | `no command` |

4. **A question:** while it is open there is no key text and its timer does not run. The question keeps its key (`x` or `X`). The text comes when the question ends: `close pane`, `close all` or `not closed`. When the pane ends by itself while the question is open, there is no text.
5. **Time:** the text goes after 3 seconds, or at the next prefix. It has its own number that goes up each time, as `notice_id` does, so the same key again starts 3 new seconds. It does not change `notice`.
6. Only the one key after the prefix is shown. A key that goes to a pane without the prefix, a paste, and Ctrl+H/J/K/L without the prefix are never shown. Nothing goes to a file or to stderr. When all panes ended there is no text.
7. `README.md`: the text and its time. `CHANGELOG.md`: one line.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | key names |
| `src/client/session.rs` | text, results, question |
| `src/client/attach.rs` | timer |
| `src/client/widget.rs` | only if the row needs it |
| `tests/attach.rs` | test 4, and two landed tests |
| `README.md`, `CHANGELOG.md` | point 7 |

Landed tests that change, and no others:
- `session.rs` `zoom_fills_the_area_and_comes_back`: the whole status text now ends with `  ^B z  zoom on`.
- `tests/attach.rs` `idle_client_does_not_draw`: wait until `split right` is gone before the second silent time, else the 3-second timer draws in it.
- `tests/attach.rs` `prefix_ctrl_a`: `contents(p).contains("^A")` would now be true from the status row alone. Look in the box of the pane, as `ctrl_l_moves_with_two_panes_and_reaches_the_shell_with_one` does.

## New tests (each by this name)

`src/client/session.rs`: 1. `key_text_table` — each row of the result table; prefix `ctrl+a` too; `Alt+x`, `Alt+^X`, `^Space`, U+202E as `?` and with Alt as `Alt+?`.
2. `keys_for_a_pane_are_never_shown` — normal keys, keys in one batch after a command, a paste, Ctrl+H without the prefix: not in `status_text`. First a control: `^B q  no command` is shown.
3. `key_text_and_question` — open question: only the question, and the timer call changes nothing; `n`, `y`, `a`, a paste; the pane ends by itself: no text; the same key twice gives a new number; with a notice both are shown.
`tests/attach.rs`: 4. `key_text_shows_and_goes` — `^B q  no command` shows, and is gone after 3 to 6 seconds with no key.

**Before you finish:** run each name alone (for `tests/attach.rs`: `--no-run`; the worker cannot run it in its sandbox, Claude runs it) and list each name with its result. The task is not finished while one name is missing. `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo deny check` are green.

**Red before the change:** tests 1, 3 and 4, and the control of test 2. No key text exists today, so mutant 1 proves the rest of test 2.

## Mutants (Claude, one at a time)

1. Each key is shown, not only the one after the prefix. 2. The text never goes. 3. Always the name of the command, also when nothing happened. 4. The text is made when the question opens. 5. No new number for the same key. 6. No check for invisible characters after `Alt+`.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `status_text` | `src/client/widget.rs:161`; tests in `session.rs`, `widget.rs`, `tests/attach.rs` | key text in the middle |

## What NOT to do

- No change under `src/server/`, no new protocol message, no new crate, no `unsafe`, no change in `tests/static_scan.rs`.
- Do not write the word `Command` in a file under `src/client/`, also not in a name or a comment: `tests/static_scan.rs:76` refuses it.
- Do not bind Ctrl+V. Do not turn on the keypad mode or keyboard enhancement flags of the outer terminal.
- Do not log or save a key or a paste.
- Do not add a setting for the text or its time.

## Acceptance

```yaml
must:
  - id: CK-M1
    text: The status row shows the key after the prefix and what it did, for 3 seconds or until the next prefix.
must_not:
  - id: CK-N1
    text: The status row shows a key that is not the one key after the prefix.   # test 2; mutant 1
  - id: CK-N2
    text: The text says that something happened when it did not.   # tests 1, 3; mutants 3, 4
evidence:
  - id: CK-E1
    proves: [CK-M1, CK-N1, CK-N2]
    mode: offline
    intent: "Claude shows that the status row names the command key and its result for 3 seconds. It never shows a key that you type into a program."
  - id: CK-E2
    proves: [CK-M1]
    mode: live
    intent: "You push the prefix key and then q. The status row shows 'no command'. After 3 seconds the text is gone."
interface:
  - "t-rex attach"
```
