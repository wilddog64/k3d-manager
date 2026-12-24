# t-rex v0.0.2 child A2b-3a: close a pane after a question (rev 3)

**Status:** LANDED — t-rex@02cebffe, offline_tested 2026-12-21 (CP-E1, CP-E2, CP-E4; 334 tests, 19 of 19 deliberate errors found); CP-E3 passed on m4, operator 2026-12-21: "all works for me" (the test server ended after close all). Rev 2 after Neon, rev 3 adds "close all" (Neon did not see that part before the build)
**Intent approved:** operator, 2026-12-21
**Approval:** question cards, 2026-12-21: close one pane: "yes for for 1 but there should have an option to close all"; close all: "Press a different key (Recommended)" (Ctrl+B, then a capital X; "Close all 3 panes? y/n"; t-rex ends; it also works after the first question is turned off)
**Parent:** [`t-rex-v0.0.2-child-a2b-split-focus-close.md`](t-rex-v0.0.2-child-a2b-split-focus-close.md), answer 3 of the operator, 2026-12-21: "it ask me first but provide an option for permnent set"; A2b-3 has two builds: a = close and ask, b = settings and "never ask again" ([`t-rex-v0.0.2-child-a2b3b-settings.md`](t-rex-v0.0.2-child-a2b3b-settings.md))
**Depends on:** A2b-2, landed (t-rex@a2bd049e)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** two behaviours: close the pane with the focus, and close all panes; each after a question
**Risk:** medium: close ends the shell and its programs; a paste must never answer the question

## Goal

Ctrl+B then `x` asks in the bottom row `Close this pane? y/n`. `y` closes the pane. Every other key means no.
Ctrl+B then a capital `X` asks `Close all 3 panes? y/n`. `y` closes all panes, and t-rex ends.

Not here: `a` (never ask again), the settings file, the start folder (A2b-3b).

## Facts (t-rex `a2bd049e`, read 2026-12-21)

- The server has `close_pane` (`src/server/session.rs:1749`): it sends SIGHUP to the group of the shell, then `pane_exited`
  with `{"signal":1}` or a code arrives. A pane that already ended gives the error `pane exited` with `"re":"close_pane"`.
- When the shell does not end, the server sends SIGKILL to the same group after `kill_after` (2 s), so the end can also be `{"signal":9}`.
  `/bin/sh` on macOS (bash 3.2, interactive) puts a job with `&` in its own group: neither signal reaches it.
- `src/client/attach.rs:321` cuts one batch of keys in parts when a new terminal size comes between them; each part is one call of `input`.
- `src/client/session.rs` is the pure state: `input(keys, single)`, `frame(v)`, `status_text()`. `Pending` holds a split that waits.
- `src/client/keys.rs` `Keys::next` gives `Action`; `x` after the prefix is `Nothing` today. `Alone` tells if a key came alone.
- `src/client/widget.rs` `draw`: the status row is gray, a notice red; a row that is too short shows the notice alone.

## Change

1. **Keys.** After the prefix, `x` without Ctrl or Alt gives `Action::Close`. `X` without Ctrl or Alt gives `Action::CloseAll`
   (a terminal can report it with or without the Shift mark).
2. **Question.** `Session` gets `closing: Option<u32>`: the pane that had the focus when `x` was pressed. `Action::Close` sets it and
   sends nothing. While it is set, `input` looks only at the question, before `Keys::next`:
   - exactly one key and `single`: `y` or `Y` without Ctrl or Alt closes; every other key means no;
   - more than one key, or not `single`: means no.
   In each case the question ends and no byte of that batch goes to a pane, also not Ctrl+B or a move.
   `Action::Close` in the middle of a batch: first send the keys before it, as Detach does. When keys come after `x` in the same batch, the question ends at once, and
   `input` returns: `Ctrl+B x y` in one paste closes nothing, and `y` goes nowhere.
   In `attach.rs`: when the question was open before a part of a batch, or opened in it, drop the later keys of that batch. The new terminal size still counts.
3. **Close.** Send `{"t":"close_pane","pane":N}`, and remember N in `closed_by_me`. The pane stays until `pane_exited`.
4. **The pane ends by itself while the question is open:** the question ends; the notice is as today. Another pane ends: the question stays,
   for the same pane. A split that waits, a new terminal size, a `resync`: the question stays for the same pane.
5. **Text.** The status row shows `Close this pane? y/n`; with one pane `Close the last pane and leave t-rex? y/n`. It is
   drawn in yellow and bold, comes before the prefix text and the pane count, and a notice does not hide it. `Close? y/n` stands there when the row has fewer columns than the question alone (the notice is not counted). So 20 columns show `Close this pane? y/n` in full.
6. **After the end** of a pane in `closed_by_me`: notice `pane closed`, not the code or signal. The last pane: restore, `t-rex: pane closed`, exit 0.
7. An error with `"re":"close_pane"` and `pane exited` gives no notice. Another error for `close_pane` gives the notice as today and removes N from `closed_by_me`.
8. **Close all.** The question is one value: for one pane, or for all. For all:
   - The same rules for the answer, for batches and for `attach.rs` as in point 2. Text: `Close all N panes? y/n`, with the number of panes now; a pane that ends or a split that
     arrives changes the number. In a row that is too short: `Close all? y/n`. With one pane, `X` does the same as `x`.
   - `y` sends `close_pane` for each pane, one message each, and puts each in `closed_by_me`. A split that still waits: its pane gets `close_pane` as soon as `pane_created` comes.
   - A second `X` or `x` after `y` does not send `close_pane` again for the same pane.
   - After the last `pane_exited`: restore, `t-rex: all panes closed`, exit 0. If a pane cannot be closed, it stays, with the notice of point 7.
9. **Docs.** `README.md` key table: Ctrl+B then `x`, Ctrl+B then `X`. `CHANGELOG.md`: one line.

## Files

| File | Change |
|---|---|
| `src/client/keys.rs` | `Action::Close`, `Action::CloseAll` |
| `src/client/session.rs` | question, close, texts |
| `src/client/attach.rs` | drop later keys of a batch after the question |
| `src/client/widget.rs` | question in the status row |
| `tests/attach.rs` | pty tests |
| `README.md`, `CHANGELOG.md` | keys; one line |

## Landed tests that change

- `src/client/keys.rs` `prefix_behavior`: Ctrl+B then `x` is `Close`. The check for a key without a function uses `q`.
- `src/client/session.rs` `dirty_table`: the row with Ctrl+B and `x` uses `q`.

## New tests

`src/client/session.rs` (pure):
1. `question_answers` — a table: y, Y, n, Esc, Enter, Ctrl+Y, Ctrl+B, Ctrl+L, `x`, an arrow; steps and question after each. Only y and Y give `close_pane`, and no
   row gives an `input` or a `set_layout` step.
2. `paste_never_answers` — keys `y`, `Enter` in one batch; and one `y` with `single` = false; and Ctrl+B, `x`, `y` in one batch, and Ctrl+B, `x`, `y`, `z`: no `close_pane`, no `input`; the question is gone.
   Control: the same `y` with `single` = true closes.
3. `question_stays_with_its_pane` — question for pane 1; then a split answer gives pane 2 the focus; then `y`: `close_pane` for pane 1.
4. `pane_ends_while_asked` — `pane_exited` for that pane ends the question, a `y` after it goes to the pane with the focus as a letter; for another pane it stays.
5. `closed_text` — after `y`, `pane_exited` with signal 1 gives `pane closed`; without `y` it gives `pane exited (signal 1)`; the last pane gives `t-rex: pane closed`.
6. `close_errors` — point 7, both cases.

13. `close_all_asks_and_closes_each` — three panes: `X`, then `n`: no step; `X`, then `y`: three `close_pane`, one for each pane; `x` and `y` after it: no fourth. One pane: the question of `x`.
    The three `pane_exited` give `t-rex: all panes closed` only after the last. `X`, `y` in one batch, and `y` with `single` = false: no `close_pane`.
14. `close_all_takes_the_waiting_split` — split waits, `X`, `y`, then `pane_created`: that pane gets `close_pane` too.

`src/client/widget.rs`: 7. `question_is_drawn` — 80, 20 and 19 columns, one and two panes, with a notice at the same time; also `Close all 3 panes? y/n`.

`tests/attach.rs`:
8. `close_asks_and_y_closes` — two panes: Ctrl+B, `x`; the question shows; `n`: both stay, and the shell has no `n`; again with `y`: one pane that fills the area, `pane closed`.
9. `close_ends_the_program` — `echo pid-$$; exec sleep 1000` in a pane, close it: that process ends within 5 s. (Not with `&`, see Facts.)
10. `paste_during_the_question_closes_nothing` — question open, one write of `y\r`: both panes stay, no pane shows `y`. The same with one write of Ctrl+B, `x`, `y`.
12. `resize_does_not_split_the_answer` — in `attach.rs`, as a pure function over the events: `y`, new size, `z` with the question open: no close, no `input`, the size is sent.
11. `close_the_last_pane_leaves` — one pane, `x`, `y`: exit 0, `t-rex: pane closed`, terminal restored, the server ends as after `exit`.

15. `close_all_ends_t_rex` — three panes, Ctrl+B, `X`, `y`: exit 0, `t-rex: all panes closed`, terminal restored, the server ends, the three shells end.

## Mutants (Claude, one at a time)

1. Close without the question. 2. `single` not used. 3. Enter closes too. 4. The pane with the focus now closes. 5. The answer key also goes to
the shell. 6. `closed_by_me` not used. 7. The end of another pane ends the question. 8. `input` goes on after
`Action::Close`. 9. The keys after a new size are not dropped. 10. `X` closes without the question.
11. `X` closes only the pane with the focus. 12. The waiting split is forgotten. 13. t-rex ends after the first pane, not the last.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `close_pane` | server; no client | writer `src/client/session.rs` |
| Ctrl+B then `x` | nothing | question to close |
| Ctrl+B then `X` | nothing | question to close all |

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all) and `cargo deny check` green on m4.
- No new crate, no change under `src/server/`, no change in `src/layout.rs`. The list of environment names that go to a pane stays as it is.
- Report each test name with its result, and each change that this plan does not name.

## What NOT to do

- Do not write a settings file and do not accept `a`; `a` means no in this build.
- Do not close on a time limit, and do not send a signal from the client.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`. If a step cannot be done as written, stop and report it.

## Acceptance

```yaml
must:
  - id: CP-M1
    text: Ctrl+B then x asks in the bottom row, and y closes the pane that had the focus when x was pressed.
  - id: CP-M2
    text: Ctrl+B then X asks, and y closes all panes and ends t-rex. (Mutants 11, 12, 13.)
must_not:
  - id: CP-N1
    text: A pane closes without one single y as the answer, also when a paste contains y. (Mutants 1, 2, 3, 10.)
  - id: CP-N2
    text: Another pane closes than the pane in the question. (Mutants 4, 7.)
  - id: CP-N3
    text: The answer key, or a key pasted after it, reaches a program. (Mutants 5, 8, 9.)
evidence:
  - id: CP-E1
    proves: [CP-M1, CP-N2, CP-N3]
    mode: offline
    intent: A test asks to close one of two panes. With n, both panes stay. With y, that pane closes and the other pane fills the screen. The shell does not get the letter.
  - id: CP-E2
    proves: [CP-N1]
    mode: offline
    intent: A test pastes text with the letter y while the question is open. No pane closes.
  - id: CP-E3
    proves: [CP-M1, CP-M2]
    mode: live
    intent: On m4 you make two panes. You press Ctrl+B and then x. You read the question, and you press n. Then you do it again and press y. Only that pane closes. Then you press Ctrl+B and X, and you press y. All panes close, and t-rex ends.
  - id: CP-E4
    proves: [CP-M2, CP-N1]
    mode: offline
    intent: A test makes three panes and presses Ctrl+B and then X. T-rex asks. After y, all three shells end, and t-rex ends.
interface:
  - "t-rex attach"
```
