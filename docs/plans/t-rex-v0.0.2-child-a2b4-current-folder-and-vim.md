# t-rex v0.0.2 child A2b-4: a new pane opens in the folder of the current pane (rev 2)

**Status:** LIVE-VERIFIED — t-rex@b7d1b37 (Linux lint fix 8e2b92a), 2026-12-22, offline_tested (CV-E1: all 9 mutants red); CV-E2 (live, operator) passed 2026-12-22: after a `cd` to `k3d-manager/docs`, the split opened there. Rev 2, built by Luna in one round and three corrections
**Approval:** question card, 2026-12-21: "Program in front (Recommended)"; re-scope the same day, "yes": only the current folder
**Intent approved:** standing approval, 2026-12-22
**Parked:** vim and fzf first for Ctrl+H/J/K/L, and `t-rex move` (operator, 2026-12-21, "yes"). Their design is rev 1 of this file: `git show 6c1a4cc4:docs/plans/t-rex-v0.0.2-child-a2b4-current-folder-and-vim.md`
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md); deferred from [`a2b3b`](t-rex-v0.0.2-child-a2b3b-settings.md)
**Depends on:** A2b-3b and A2e (both LIVE-VERIFIED), t-rex@e0b319e0
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** one behaviour
**Risk:** low: a wrong answer changes only the folder in which a pane starts

## Goal

With `"new_pane_folder": "current"`, a split opens in the folder of the program in front of the focused pane. If that is not possible, in the folder of the pane's shell. If that is not possible, in the start folder, with a notice.

## Facts (t-rex `e0b319e0`, read 2026-12-22)

1. `src/client/attach.rs:28` `choose_folder` gives `cwd` for `new_pane`; `:74` handles `Step::NewPane`, and `run` makes the first pane.
2. `src/server/session.rs` `process_request`, `Some("new_pane")`: reads `cwd` and calls `engine.spawn`; `finish_create_with` (`:1431`) sends `pane_created`. `struct Pane` (`:80`) has `pty` and `pgid`. `src/server/pty.rs` `resolve_cwd` checks the folder.
3. Unknown keys in a message are ignored (`docs/ui-protocol.md`). So an old server ignores a new key.
4. **`unsafe` is forbidden**: `#![forbid(unsafe_code)]` in `src/main.rs` and `src/lib.rs`, and `tests/static_scan.rs`. So `proc_pidinfo` of rev 1 is not possible. `nix::unistd::tcgetpgrp` is safe and its features are on.
5. `tests/static_scan.rs:74` allows `Command` in `src/server/pty.rs`, not in `session.rs`.
6. **Proof (Claude, m4, macOS 27.3.1, 2026-12-22):** `/usr/sbin/lsof -w -b -a -p PID -d cwd -F0n` prints `p<pid>\0\nfcwd\0n<path>\0\n`, rc 0. Without `-b`: 40 runs, median 16 ms, most 17 ms; with `-b` 8 to 10 ms in 4 runs. `LC_ALL=en_US.UTF-8` gives
   Chinese names as they are; `LC_ALL=C` or no `LC_ALL` gives `\xe4…`. A line feed in a name comes as the two characters `\n`, so that folder is not found. A folder that was removed is still printed. A process of another user or no process: rc 1, no output.
   `tcgetpgrp` on the PTY master gives the program in front (proof of 2026-12-21, rev 1 fact 5).

## Change

1. **Protocol:** `new_pane` gets the optional number `cwd_from`, a pane. The server looks for the folder of that pane; if it finds none, it uses `cwd` as today. When the request had `cwd_from`, `pane_created` has `"cwd_from": true` (folder found and used) or `false`. A wrong type or an unknown or ended pane: `false`, no error.
2. **Server**, `src/server/pty.rs`: `folder_of(pid) -> Option<PathBuf>`. macOS: the program of fact 6 by its full path, `env_clear`, only `LC_ALL=en_US.UTF-8`, stdin and stderr null, at most 8192 bytes read, at most 500 ms, then kill and wait. Linux: `read_link` of `/proc/<pid>/cwd`.
   Only an absolute path that is a folder now counts. Start the program under `FORK_LOCK`, but do not hold the lock while waiting. Order: the process group in front (`tcgetpgrp` on `pane.pty`), then `pane.pgid`. The two together at most 500 ms.
   `process_request` holds no lock of the engine or a pane while it looks.
3. **Client:** `src/settings.rs` accepts `"current"`. `Step::NewPane` gets `from`, the pane that is split. With the setting `current`, `new_pane` has `cwd_from` = `from` and `cwd` = the start folder; with another setting there is no `cwd_from`. The first pane of a session: the start folder, no notice.
   With the setting `current`, a `pane_created` for a split without `"cwd_from": true` (also from an old server) shows the notice `settings: current folder not found`. The split works.
4. **Docs:** `docs/ui-protocol.md` both messages; `README.md` the value `current` in place of "will be supported later"; `CHANGELOG.md` one line.

## Files

| File | Change |
|---|---|
| `src/server/pty.rs` | `folder_of` |
| `src/server/session.rs` | `cwd_from` in `new_pane` and `pane_created` |
| `src/client/attach.rs`, `src/client/session.rs` | `from`, `cwd_from`, notice |
| `src/settings.rs` | accept `current` |
| `tests/attach.rs`, `tests/pane.rs` | tests 5 to 9 |
| `README.md`, `CHANGELOG.md`, `docs/ui-protocol.md` | point 4 |

Landed tests that change: `src/settings.rs` (the case with `"current" folder is not ready yet`, now accepted) and the tests in `src/client/session.rs` that name the fields of `Step::NewPane`. No other expected value changes.

## New tests (each by this name)

`src/server/pty.rs`: 1. `folder_of_a_child` — a child started in a temporary folder with the name `中文 資料夾`: this folder, after `canonicalize`. 2. `folder_of_nothing` — an ended process, and a child whose folder was removed: `None`.
3. `folder_of_is_limited_in_time` (macOS) — the inner function gets the path of a stub that sleeps 10 s: `None` in less than 2 s, and the stub is gone.
`src/client/session.rs`: 4. `split_names_its_pane_and_missing_folder_is_said` — `from` is the pane focused at the key; setting `current`: `pane_created` with `true` no notice, with `false` and without the key the notice; setting `start`: never a notice.
`tests/pane.rs`: 5. `cwd_from_values` — a pane that did `cd`, `cwd_from` its number: `true`, and `pwd` in the new pane prints the folder; an unknown pane, a text, an ended pane: `false`, and `pwd` prints `cwd`; no `cwd_from`: the key is not in `pane_created`.
`tests/attach.rs`, setting `current`: 6. `current_folder_follows_cd` — first control: before `cd`, a split starts in the start folder; `cd`, split, `pwd` prints the new folder.
7. `current_folder_is_of_the_program_in_front` — the shell stays in A and runs `(cd B; exec sleep 60)`; the split starts in B. After Ctrl+C a split starts in A.
8. `current_folder_gone_says_so` — the folder is removed after `cd`: start folder, notice, and the split works.
9. `fixed_folder_wins_over_current_pane` — setting an absolute path, `cd` elsewhere, split: the fixed folder.
The worker cannot run `tests/attach.rs` and maybe `tests/pane.rs` in its sandbox; Claude runs them. A test that looks for a printed folder must not find the typed command in its place: print a word made by the shell, for example `echo DIR_$((40+2))_$(pwd)` and look for `DIR_42_`.

**Before you finish:** run each name alone (for `tests/attach.rs`: `--no-run`) and list each name with its result. The task is not finished while one name is missing.

## Mutants (Claude, one at a time)

1. The shell's folder always. 2. The program in front only. 3. No `is_dir` check. 4. No time limit. 5. `LC_ALL` left out. 6. `cwd_from` always `true`. 7. The client sends `cwd_from` with each setting. 8. `from` is the focus at `pane_created`. 9. No notice when the key is missing.

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `new_pane` | writer `src/client/attach.rs` (2 places); reader `src/server/session.rs` | new optional key `cwd_from` |
| `pane_created` | writer `src/server/session.rs` `finish_create_with`; readers `src/client/session.rs`, `src/client/attach.rs` | new key `cwd_from`, only when asked |
| `new_pane_folder` | `src/settings.rs`, `src/client/attach.rs`; the operator by hand | `current` accepted; an older t-rex shows its old message |

## What NOT to do

- No `unsafe`, no new crate, no change in `tests/static_scan.rs`.
- Do not read the folder from what a program prints (titles, OSC 7). Do not search `PATH`.
- Do not build the vim, fzf or `t-rex move` parts of rev 1.

## Acceptance

```yaml
must:
  - id: CV-M1
    text: With the setting current, a new pane starts in the folder of the program in front of the pane that is split, else in the folder of its shell.
must_not:
  - id: CV-N1
    text: A folder that is gone, or a slow or failed answer, stops the split or shows no notice.   # tests 3, 4, 8
  - id: CV-N2
    text: Another value of new_pane_folder changes its behaviour.   # tests 4, 9
evidence:
  - id: CV-E1
    proves: [CV-M1, CV-N1, CV-N2]
    mode: offline
    intent: "Claude shows with real shells that a new pane opens in the folder where you are, and that a removed folder gives a message and not a broken split."
  - id: CV-E2
    proves: [CV-M1]
    mode: live
    intent: "You set the folder to current, go to a folder in one pane, and split. The new pane is in the same folder."
interface:
  - "t-rex attach"
  - "$XDG_CONFIG_HOME/t-rex/settings.json (new_pane_folder: current)"
  - "docs/ui-protocol.md (new_pane, pane_created)"
```
