# t-rex v0.0.2 child A2b-3b: settings for "ask before close", the start folder and the prefix key (rev 4)

**Status:** LIVE-VERIFIED — t-rex@0ccac40e, offline_tested 2026-12-21 (SE-E1, SE-E2); SE-E3 passed on m4-air, operator 2026-12-21 12:27-12:31: `a` saved `{"ask_before_close": false}`, next Ctrl+B `x` closed with no question (`t-rex: pane closed`), with `new_pane_folder` and `"prefix": "ctrl+a"` Ctrl+A `|` split and Ctrl+B `|` did nothing ("now it works"); a first try read an unchanged file (times checked), not a defect. History: 2026-12-21 (Claude): rev 2 after Neon (READY WITH FIXES, 5 blocking, all taken in); rev 3 adds "do not ask" for close all (operator, 2026-12-21: "at the same time, it should have an option to close without asking next time"; rev 4 after Neon's second look: READY WITH FIXES, 3 blocking here and 2 for the landed A2b-3a, all taken in); dispatch after A2b-3a lands
**Intent approved:** operator, 2026-12-21
**Approval:** question card, 2026-12-21: "Yes, build it next (Recommended)" (never ask again for one pane and for all, each with its own switch; Ctrl+A as command key; fixed folder; a damaged file does not stop t-rex)
**Parent:** [`t-rex-v0.0.2-child-a2b-split-focus-close.md`](t-rex-v0.0.2-child-a2b-split-focus-close.md), answers 3 and 4 of the operator, 2026-12-21: "it ask me first but provide an option for permnent set"; "same as a project but should allow configurable like iTerm directory advance settings"
**Depends on:** A2b-3a ([`t-rex-v0.0.2-child-a2b3a-close.md`](t-rex-v0.0.2-child-a2b3a-close.md))
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** three behaviours: `a` = close and never ask again; the folder of a new pane; another prefix key (operator, 2026-12-21: "can we use ctrl+a as a command prefix?"; moved here from A2c)
**Risk:** low: a new small file; a bad file must never stop `t-rex attach`

## Goal

The question of A2b-3a gets a third answer: `Close this pane? y/n, a = never ask again`. `a` closes the pane and saves the choice. A setting gives the
folder in which a new pane starts: the folder where you started t-rex, or a fixed folder. A setting gives the prefix key, for example Ctrl+A.

Not here: the folder of the current pane and vim (A2b-4), paste guard (A2c), a settings screen.

## Facts (t-rex `a2bd049e`, read 2026-12-21)

- `src/config.rs:28` finds `sources.json` in `$XDG_CONFIG_HOME/t-rex`, else `$HOME/.config/t-rex`. `load` refuses links and files or folders
  that another user can change (`check_perms`, `src/source.rs`). It is not enough here: without a file it returns before it looks at the folder,
  it does not refuse a pipe, and it opens without `O_NOFOLLOW`. `t-rex init` makes the folder with mode 0700 (`src/main.rs:77-160`).
- `sources.json` names programs that t-rex runs. The client must not write that file, so the settings get their own file.
- `src/server/pty.rs:43` `resolve_cwd_with`: a folder that cannot be used becomes the home folder, without a message.

## Steps

The build has three steps. After each step the worker stops and reports; Claude checks it and sends the next one.

1. Corrections C1 to C5, and `src/settings.rs` alone with tests 1 to 7 and 14. No use of the settings yet.
2. Points 1 to 7 and 9 in the client, with tests 8, 9 and 13, and the texts. `README.md`, `CHANGELOG.md`.
3. `tests/attach.rs`: the Harness, tests 10, 11, 12 and 15. The worker cannot run them in its sandbox; Claude runs them.

**Do step 1 only, then stop.**

## Corrections to A2b-3a first (Neon, second look at t-rex@02cebffe)

Do these before the settings, each with a red test first:

- **C1.** `X` asks for all when there is more than one pane OR a split waits. Today one pane with a waiting split counts as one pane, and the new pane stays alive. Text then: `Close all 2 panes? y/n` (the waiting pane counts).
- **C2.** While `close_waiting_split` is set, the end of the last known pane does not end t-rex: it waits for `pane_created` (then closes that pane, and its end ends t-rex) or for the error of `new_pane` (then t-rex
  ends as after the last pane). Today t-rex leaves, and the new pane and the server stay.
- **C3.** The question for all becomes the question for the one pane that is left, when only one pane is left and no split waits. The last text is then `t-rex: pane closed`.
- **C4.** An error for `close_pane` other than `pane exited` does not clear `close_waiting_split`: the waiting pane still closes, because the user asked for all.
- **C5.** Tests that were missing: `[Ctrl+B, X, y]` in one batch, `X` then `y` with `single` = false, `[Ctrl+B, x, y, z]` from a state without a question.

## Change

1. **File.** `settings.json` beside `sources.json`, module `src/settings.rs`:
   `{"ask_before_close": true, "ask_before_close_all": true, "new_pane_folder": "start", "prefix": "ctrl+b"}`. Each key is optional; these are the default values.
   `new_pane_folder` is `"start"` or an absolute path. `"current"` is refused with the message of point 3 until A2b-4.
2. **Read** once, when `t-rex attach` starts. The folder must be a folder and not a link, and `check_perms` must accept it. Open the file with `O_NOFOLLOW` and `O_NONBLOCK`; it
   must be a normal file, and `check_perms` must accept it. Read at most 65537 bytes; more than 65536 is too large. The user id comes from `nix::unistd::getuid()`.
   No file, or no home folder: the default values, no message.
3. **A bad file or value** never stops attach. That value (or all, when the file cannot be read) gets its default, and one notice shows:
   `settings: <key> invalid`, `settings: unsafe permissions`, `settings: not valid JSON` (also for a list or a text in place of an object), `settings: file too large`, or `settings: "current" folder is not ready yet`. The first problem only.
4. **`a`** counts like `y` in A2b-3a (one single key, without Ctrl or Alt; `A` too). It closes the pane, sets the value for this run, and saves
   `"ask_before_close": false`. Then Ctrl+B `x` closes at once. In the question of Ctrl+B `X` (close all, A2b-3a), `a` closes all panes and
   saves `"ask_before_close_all": false`; then Ctrl+B `X` closes all at once. Each question has its own key: `a` in one never changes the other. With one pane and no waiting split, `X` asks as `x` does and uses the key of `x`; with a waiting split it uses the key of all.
   With a question turned off, `x` or `X` acts only as the last key of its batch. When keys come after it in the same batch, nothing closes and the later keys are dropped, as with the question.
5. **Save.** Check the folder as in point 2, also when there is no file. Read the file again with the checks of point 2, change only the key of this question, keep the other and unknown keys. Write a new file with a
   name of its own (process id and a random part), `create_new`, mode 0600, in the same folder; `sync_all`; check the folder and the present file again (file: same device, inode, length and
   change time with nanoseconds as at the read, or still no file; folder: same device and inode); then rename. After an error, remove the new file. A missing folder is made with mode 0700, its parents too, as `t-rex init` does (`src/main.rs:93`; do not change that file), and then checked as in point 2. When the
   present file fails a check or is not a JSON object: do not write. On each failure the notice is `settings: not saved; t-rex asks again next time`; the pane still closes.
6. **Folder.** `"start"`: as today. An absolute path: `new_pane` gets this `cwd`, also for the first pane. If it is not a folder when the pane is made:
   the start folder, and the notice `settings: new_pane_folder not found`. A value that starts with `~` or `$`, or has a NUL, is `invalid`; a `$` later in the path is a normal letter.
   `Session` stays pure: a split gives `Step::NewPane { rows, cols }`, and `attach.rs` finds the folder, builds the message, and calls `session.set_notice` (now public). The first pane uses the same function;
   its notice shows when the session is made, but a notice about the settings file goes first.
7. **Text.** `Close this pane? y/n, a = never ask again`; the last pane: `Close the last pane and leave t-rex? y/n, a = never ask again`; close all: `Close all 3 panes? y/n, a = never ask again`; when the row is shorter than the question: `Close? y/n/a` or `Close all? y/n/a`.
8. **Docs.** `README.md`: the file, its keys, that Ctrl+A does not reach t-rex in a tmux that uses it, and how to turn each question on again (`"ask_before_close": true`, `"ask_before_close_all": true`). `CHANGELOG.md`: one line.

9. **Prefix.** `"prefix"` is `ctrl+` and one small letter. Refused as `invalid`, with Ctrl+B in its place: `c`, `d`, `z` (they stop programs),
   `h`, `j`, `k`, `l` (move), `i`, `m` (the same bytes as Tab and Enter). `Keys` gets the letter when it is made. Prefix twice sends its byte (Ctrl+A = `0x01`). Ctrl+Alt and the letter is not the prefix, first or second time. With another
   prefix, Ctrl+B goes to the program as each other key. The status row says `Ctrl+A: press the next key`.

## Files

| File | Change |
|---|---|
| `src/settings.rs` (new), `src/lib.rs` | read, check, save |
| `src/config.rs` | share the checks; no change in behaviour |
| `src/client/keys.rs` | the prefix letter |
| `src/client/session.rs` | `a`, `ask`, folder of a new pane, prefix text |
| `src/client/attach.rs` | load at start, save step, notices |
| `src/client/widget.rs` | text |
| `tests/attach.rs` | pty tests |
| `README.md`, `CHANGELOG.md` | settings; one line |

`Session` stays pure: `a` gives a new `Step::SaveNeverAsk` (with the key: one pane or all), and `attach.rs` does the write.

## Landed tests that change

- `src/client/keys.rs`: `Keys(true)` in `prefix_table` (8 places) becomes a small test function that makes `Keys` after the prefix.
- `src/client/keys.rs` `close_actions_require_plain_x_after_prefix`: also uses `Keys(true)`.
- `src/client/session.rs` `close_all_asks_and_closes_each` and each other test that compares the text of a question: the new texts.
- `src/client/widget.rs` `question_is_drawn` (from A2b-3a): the new texts.
- Tests that read the `new_pane` step of a split: now `Step::NewPane`. The callers of `Session::new`, only if its arguments change.
- `tests/attach.rs`: `Harness::start_at`, `Harness::attach_to` and the two direct `blocking::Command` starts (now lines 596 and 696) set `XDG_CONFIG_HOME`. The folder is below the home folder that
  `attach_to` gets, so a second start sees the file of the first. A folder below its own new `root` would hide it.

## New tests

`src/settings.rs`, each in its own temporary folder, never the real one: 1. `defaults_without_a_file`. 2. `reads_all_keys` (the two close keys have different values, both ways round). 3. `bad_values_keep_the_others` — a table: wrong types,
relative path, `~/x`, empty text, `current`, not JSON, an array, more than 64 KiB. 4. `unsafe_files_are_refused` — writable for others, a link, a pipe (returns at once), a folder writable for others, a folder that is a link, another owner (the check gets a wrong user id). Each file has values that are not the default,
and the result must be the default. 5. `save_keeps_unknown_keys_and_mode`
— each of the two close keys saved alone leaves the other as it was, mode 0600, other keys the same, no other file left behind. 6. `save_refuses_a_bad_file` — not JSON, `[]`, a link: the bytes stay the same. No file, but a folder that is a link or writable for others: no file is made. The file changes between read and rename, once in place and once as a new file: not written. 7. `save_makes_the_folder`.

`src/client/session.rs`: 8. `a_closes_and_saves` — steps `close_pane` and `SaveNeverAsk`; the next `x` closes at once; `a` with `single` = false does nothing. The same for `X`; after `a` for `x`, `X` still asks, and the other way round. `[a, Enter]`, `[Ctrl+B, x, a]`: no close, no save. Question off: `[Ctrl+B, x]` closes, `[Ctrl+B, x, z]` and `[Ctrl+B, X, z]` close nothing. 9. `split_gives_new_pane_step`.

`src/client/keys.rs`: 13. `other_prefix` — with `a`: Ctrl+A then each key of `prefix_table`; twice gives byte 1; Ctrl+B gives byte 2. `src/settings.rs`: 14. `prefix_values` — each letter, capital letters, `ctrl+`, `alt+a`, `a`.

`tests/attach.rs`: 10. `never_ask_again_survives_a_restart` — `a` for `x`, detach, attach again: `x` closes with no question, `X` still asks; `a` for `X`; a new start with two panes: `X` closes all with no question. 11. `fixed_folder` — `pwd` in the first and in a new pane; then the folder is removed, and one more split shows the notice and starts in the start folder. 12. `bad_settings_do_not_stop_attach` — the notice shows and the
shell works. 15. `prefix_ctrl_a` — a split and a detach with Ctrl+A. The Harness makes its own `XDG_CONFIG_HOME` folder, gives it to every start of t-rex, and asserts that it is below its temporary folder.

## Mutants (Claude, one at a time)

1. `a` does not save. 2. `a` works from a paste. 3. Save drops unknown keys. 4. Save writes over a bad file. 5. Checks of owner and mode left out. 6. A bad value ends attach. 7. The fixed folder is only used
for the first pane. 8. A folder that does not exist gives no notice. 9. Ctrl+B is still a prefix when `a` is set. 10. Prefix twice always sends byte 2. 11. `a` for `x` turns off the question of `X` too (once in `session.rs`, once in `settings.rs`). 12. C1, C2 and C3 undone, one at a time.
13. Only device and inode compared before the rename.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `settings.json` | none | reader and writer `src/settings.rs`; the operator by hand |
| `sources.json` | `src/config.rs`, `src/main.rs` | unchanged, never written by attach |
| `cwd` in `new_pane` | writer `src/client/attach.rs`, `src/client/session.rs`; reader server | the fixed folder, when set |

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all) and `cargo deny check` green on m4.
- No new crate, no change under `src/server/`. The list of environment names that go to a pane stays as it is.
- Report each test name with its result, and each change that this plan does not name.

## What NOT to do

- Do not write `sources.json`. Do not read or write the operator's real settings in a test.
- Do not add other settings.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`. If a step cannot be done as written, stop and report it.

## Acceptance

```yaml
must:
  - id: SE-M1
    text: The answer a closes the pane, and t-rex never asks again, also after a new start, until the operator changes the setting. (Mutant 1.)
  - id: SE-M2
    text: A new pane starts in the folder where t-rex was started, or in the fixed folder from the settings; a folder that is gone gives a message. (Mutants 7, 8.)
  - id: SE-M3
    text: With "prefix" set to ctrl+a, Ctrl+A starts a t-rex command, and Ctrl+B goes to the program. (Mutants 9, 10.)
must_not:
  - id: SE-N4
    text: Never ask again for one pane also turns off the question for all panes. (Mutant 11.)
  - id: SE-N1
    text: A paste turns the question off. (Mutant 2.)
  - id: SE-N2
    text: Saving loses or damages other settings. (Mutants 3, 4.)
  - id: SE-N3
    text: A bad settings file stops t-rex attach, or its content is used after a failed check. (Mutants 5, 6.)
evidence:
  - id: SE-E1
    proves: [SE-M1, SE-N1, SE-N4]
    mode: offline
    intent: A test answers the question with a. The pane closes. After a new start, t-rex closes a pane and does not ask. A pasted letter a changes nothing. Close all still asks, until you answer that question with a too.
  - id: SE-E2
    proves: [SE-M2, SE-M3, SE-N2, SE-N3]
    mode: offline
    intent: A test sets a fixed folder, and each new pane starts there. A test sets Ctrl+A as the command key, and it makes a new pane. A test uses a damaged settings file. T-rex starts, shows a message, and does not change the file.
  - id: SE-E3
    proves: [SE-M1, SE-M2, SE-M3]
    mode: live
    intent: On m4 you close a pane with a. You close one more pane, and t-rex does not ask. You set a fixed folder in the file. A new pane starts in that folder. You set Ctrl+A as the command key, and it makes a new pane.
interface:
  - "t-rex attach"
  - "$XDG_CONFIG_HOME/t-rex/settings.json"
```

## Build notes (Claude, 2026-12-21)

- Three steps by Luna, each checked by Claude. Changes by Claude after step 3: the message "not saved" stays when the pane closes (`pane closed` replaced it at once); four new tests in `tests/attach.rs` corrected (one pane has no border, a long path wraps, text read too early).
- **Not named in this plan:** when the terminal window closed while t-rex was drawing, `t-rex attach` ended with code 1 in place of 128 (older than this plan; seen in 1 of 10 runs on Linux). Fixed in `src/client/attach.rs`, test `closed_terminal_during_output_ends_with_128` (red before).
- The save refused a `~/.config` that is a link or that the group can write; `t-rex init` accepts both. Now the same as init: only the `t-rex` folder and the file are checked. Found because three unit tests failed on Linux with umask 002 (their files were writable for the group, t-rex refused them correctly; the tests now set the mode).
