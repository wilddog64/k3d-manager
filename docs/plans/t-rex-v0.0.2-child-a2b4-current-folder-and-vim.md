# t-rex v0.0.2 child A2b-4: new pane in the current pane's folder; vim gets Ctrl+H/J/K/L first

**Status:** SPEC rev 1, TO TRIM — 2026-12-21 (Claude): re-scoped by the operator to the current folder only (below); Neon review `review-trex-a2b4-neon` running on rev 1; not dispatched.
**Approval:** question card, 2026-12-21: "vim family + fzf"; "Yes, in A2b-4" (move to the next t-rex pane from vim's last window); "Program in front (Recommended)"
**Re-scope (operator, 2026-12-21):** "we should come back to focus ai command center idea but allow some light way tmux function, those basic keyboard movement. the main idea should focus on how t-rex can present the command flow between agents and I. we need some terminal function but should not be too complicate as you can execute most of the commands except some sudo commands. what do you think?" — then "yes" to Claude's proposal: trim A2b-4 to the current folder only; vim navigation, `t-rex move`, copy mode, windows, zoom and layout templates parked; v0.0.3 = read-only flow view (needs-you list, running agents and their last messages, events line); v0.0.4 = answer approvals in t-rex and the one-time window for sudo and passwords (child C).
**Rev 2 needed (Claude):** remove Change 3 and 4, decisions 1 and 2, the `name` field of `pane_front`, tests 5–13 and CV-M2, CV-M3, CV-N1, CV-N3; keep the current folder (decision 3, Change 1 without `name`, Change 2, tests 1–4). The vim and move parts stay below as the parked record.
**Intent approved:** pending
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md) (A2b split, operator 2026-12-21 08:15: "A2b-4 current folder
and vim"); deferred from [`a2b2`](t-rex-v0.0.2-child-a2b2-split-and-move.md) and [`a2b3b`](t-rex-v0.0.2-child-a2b3b-settings.md)
(`"current"` is refused today with "settings: \"current\" folder is not ready yet").
**Depends on:** A2b-3b (LIVE-VERIFIED, t-rex@0ccac40e)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Scope:** three behaviours (the most for one build): `new_pane_folder: "current"`; Ctrl+H/J/K/L go to vim or fzf
when it is in front of the pane; `t-rex move` lets vim hand the move to t-rex at its last window
**Risk:** low to medium: one new server request; a wrong answer only changes which folder a pane starts in or where
one key goes

## Goal

With `"new_pane_folder": "current"` a split opens in the folder of the program in front of the focused pane, as tmux's
`#{pane_current_path}` does. When vim is the program in front of the focused pane, Ctrl+H, J, K, L go to vim (its own
window moves), not to t-rex; at vim's last window in that direction, vim calls `t-rex move <way>` and t-rex moves to
the next pane, as `vim-tmux-navigator` does in tmux. The prefix then `h j k l` still moves between panes.

## Facts (t-rex `dbf6142`, read 2026-12-21)

1. The client chooses a new pane's folder: `src/client/attach.rs:28-44` `choose_folder` (`start` or a fixed absolute
   folder); it sends `{"t":"new_pane", …, "cwd": …}` (`:80`, `:203`). The server passes `cwd` to `pty::open`
   (`src/server/session.rs:1668-1676`, `:673`; `src/server/pty.rs:39-88`, `resolve_cwd`).
2. `src/settings.rs:108-128`: `"current"` is refused with the message above; `start` and absolute folders are accepted.
3. Ctrl+H/J/K/L without the prefix: `src/client/keys.rs:128-137` — `Move` when `panes > 1` and the key came alone
   (`Alone`, `:47-66`, so a paste is not a move); otherwise `Send` of the byte. With the prefix: `h j k l` move
   (`:110-113`), Ctrl+H/J/K/L send the byte (`:85-87`).
4. Only the server holds each pane's PTY master; the client knows only pane ids.
5. **Proof (Claude, m4, macOS 27.3, vim 9.2, python `pty` + `ctypes` on `/usr/lib/libproc.dylib`, 2026-12-21):** on a
   PTY master fd, `tcgetpgrp` returns the foreground process group: the shell's pid when idle, vim's when vim runs, the
   shell's again after `:qa!`. `proc_name(pgrp)` gives `zsh`, `vim`, `zsh`; `proc_pidinfo(pgrp, PROC_PIDVNODEPATHINFO)`
   gives the folder after `cd` (`…/probe/d1`) for both zsh and vim. Same calls as tmux's `osdep-darwin.c`
   (`osdep_get_name`, `osdep_get_cwd`). Bindings: `libc` 0.2.191 (Cargo.lock) has `proc_pidinfo`,
   `PROC_PIDVNODEPATHINFO = 9`, `PROC_PIDTBSDINFO = 3` and `struct proc_vnodepathinfo`
   (`src/unix/bsd/apple/mod.rs:1059`, `:3983`, `:3986`, `:5480`). Linux: `/proc/<pgrp>/cwd` (link) and
   `/proc/<pgrp>/comm`, as tmux's `osdep-linux.c`; proved by the Linux CI job running the new tests, not by Claude on
   Linux yet.

## Decisions (operator, card 2026-12-21)

1. Programs that get Ctrl+H/J/K/L first, by exact name: `vim`, `nvim`, `vi`, `view`, `vimdiff`, `nvimdiff`, `fzf`
   ("vim family + fzf").
2. At vim's last window, the move goes to the next t-rex pane ("Yes, in A2b-4"): a `t-rex move` command and a vim
   snippet in the README.
3. "Current" folder = the program in front, else the pane's shell, else the start folder with a message ("Program in
   front (Recommended)").

Fact 6 (Claude, `dbf6142`): `T_REX_PANE` is set in each pane's environment today (`grep -rn T_REX_PANE src`), so a program in a pane knows its
   pane id.

## Change

1. **Server request** `{"t":"pane_front","pane":N}` → `{"t":"pane_front","pane":N,"name":"vim","cwd":"/abs"}`; `name`
   or `cwd` is `null` when not known. macOS: `tcgetpgrp` on the master, `proc_name`, `proc_pidinfo`
   (`PROC_PIDVNODEPATHINFO`); Linux: `/proc/<pgrp>/comm`, `readlink /proc/<pgrp>/cwd`. `name` is at most 16 bytes,
   control characters removed; `cwd` only when absolute and a directory. Recorded in `docs/ui-protocol.md`.
2. **`new_pane_folder: "current"`** accepted by `src/settings.rs`; on split the client asks `pane_front` for the
   focused pane and uses `cwd`; if `null`, the shell's folder (the pane's child pid, same calls); if that is `null` or
   the reply takes over 200 ms, the start folder and the notice "settings: current folder not found".
   The first pane of a session uses the start folder (no pane to ask).
3. **vim first:** for Ctrl+H/J/K/L without the prefix, when `panes > 1` and `alone`, the client asks `pane_front` for
   the focused pane; a `name` in the list of decision 1 → `Send` of the byte; else `Move` as today. A reply over 50 ms
   → `Move` (the key is not lost and not sent twice). With one pane: `Send`, as today, no request.
4. **`t-rex move left|down|up|right`** (new subcommand, for vim): reads `T_REX_PANE`, connects with the same socket and
   peer checks as `attach`, sends `{"t":"move","pane":N,"way":"left"}`, exits 0. The server sends `{"t":"move",…}` to
   each attached client; a client moves the focus only when its focused pane is `N` (a request from another pane
   changes nothing). No `T_REX_PANE`, no session, or a bad way: a message on stderr and exit 1, nothing moves.
   Recorded in `docs/ui-protocol.md`; the usage line gains `| t-rex move <way>` at the end (`tests/init.rs`
   `init_usage_errors` updated for that one line only).
5. **Docs:** `README.md`: the setting value `current`; the program list; the vim snippet (below) for the last-window
   move; `CHANGELOG.md` one line.

   ```vim
   function! s:TRexMove(way, key) abort
     let l:before = winnr()
     execute 'wincmd ' . a:key
     if winnr() == l:before && !empty($T_REX_PANE)
       call system('t-rex move ' . a:way)
     endif
   endfunction
   nnoremap <silent> <C-h> :call <SID>TRexMove('left', 'h')<CR>
   nnoremap <silent> <C-j> :call <SID>TRexMove('down', 'j')<CR>
   nnoremap <silent> <C-k> :call <SID>TRexMove('up', 'k')<CR>
   nnoremap <silent> <C-l> :call <SID>TRexMove('right', 'l')<CR>
   ```

## Tests (each by this name)

`src/server/…` unit and `tests/attach.rs` integration:

1. `pane_front_names_the_shell_then_vim` — a pane runs the shell, then `vim -u NONE -N` (skip if no `vim`), then
   `:qa!`: names `zsh`/`bash`, `vim`, the shell again. Positive control first: the shell name is not `null`.
2. `pane_front_cwd_follows_cd` — `cd` to a temporary folder: `cwd` equals it after `canonicalize`.
3. `current_folder_split_starts_where_the_pane_is` — setting `current`, `cd` to a temporary folder, split, `pwd` in the
   new pane prints that folder.
4. `current_folder_gone_uses_start_and_says_so` — the folder is removed after `cd`: the new pane starts in the start
   folder and the notice shows.
5. `ctrl_h_goes_to_vim_when_vim_is_in_front` — two panes, vim in the focused pane: Ctrl+H reaches vim (vim's
   `:nnoremap <C-h> :echo "got"<CR>` shows `got`), the focus does not move. Positive control: with the shell in front,
   Ctrl+H moves the focus.
6. `prefix_h_moves_out_of_vim` — same panes: prefix `h` moves the focus.
7. `slow_front_reply_moves_once` — a stub server answers after 100 ms: the focus moves once and no byte reaches the
   pane.
8. `pane_front_name_is_cleaned` — a program renamed with control characters (`exec -a`): the reply has none.
9. `fzf_in_front_gets_ctrl_j` — a stub program named `fzf` (a copied `cat` renamed, so the name is exact) in front:
   Ctrl+J reaches it. Positive control: the same stub named `cat` → the focus moves.
10. `move_command_moves_the_focus_from_the_named_pane` — two panes; `t-rex move right` run in the left pane moves the
    focus right.
11. `move_from_another_pane_changes_nothing` — focus on the left pane; `t-rex move right` run with `T_REX_PANE` of the
    right pane: the focus stays.
12. `move_without_a_session_exits_1` — no `T_REX_PANE`, or no server: exit 1, a message, nothing moves.
13. `vim_last_window_hands_the_move_to_t_rex` — two panes; vim with the README snippet and two vertical windows in the
    left pane: Ctrl+L moves to vim's right window (focus stays in the pane), a second Ctrl+L moves the focus to the
    right t-rex pane (skip if no `vim`).

## Acceptance

```yaml
must:
  - id: CV-M1
    text: With the setting current, a new pane starts in the folder of the program in front of the focused pane.
  - id: CV-M2
    text: When vim or fzf is in front of the focused pane, Ctrl+H, J, K, L go to it; the prefix then h, j, k, l still moves the focus.
  - id: CV-M3
    text: From vim's last window in a direction, Ctrl+H, J, K or L moves the focus to the next t-rex pane through t-rex move.
must_not:
  - id: CV-N1
    text: With a shell in front and two or more panes, Ctrl+H, J, K, L stop moving the focus.
  - id: CV-N2
    text: A folder that is gone, or a slow or failed answer, stops the split, loses the key or sends it twice.
  - id: CV-N3
    text: t-rex move run in a pane that is not focused, or outside a session, moves the focus.
evidence:
  - id: CV-E1
    proves: [CV-M1, CV-M2, CV-M3, CV-N1, CV-N2, CV-N3]
    mode: offline
    intent: Tests start a real shell in t-rex, change folder, split, and see the new pane start in that folder. A test starts vim in one pane and sees Ctrl+H reach vim, while with the shell in front Ctrl+H moves to the next pane. A test runs vim with the README lines and sees the second Ctrl+L leave vim for the next pane; t-rex move from a pane that is not focused moves nothing.
  - id: CV-E2
    proves: [CV-M1, CV-M2, CV-M3]
    mode: live
    intent: On m4 in iTerm2 you set the folder to current, cd somewhere, and split; the new pane starts there. You add the README lines to your vim settings, open vim with two windows, and press Ctrl+L twice; the first moves inside vim, the second moves to the next t-rex pane.
interface:
  - "t-rex attach"
  - "$XDG_CONFIG_HOME/t-rex/settings.json (new_pane_folder: current)"
  - "t-rex move <way>"
  - "docs/ui-protocol.md (pane_front and move requests)"
```

## Files

| File | Change |
|---|---|
| `src/server/session.rs`, `src/server/pty.rs` (or a new `src/server/front.rs`) | `pane_front`, `move` forward |
| `src/client/attach.rs`, `src/client/keys.rs` | current folder; vim-first rule; `move` from the server |
| `src/settings.rs` | accept `current` |
| `src/main.rs` (and a new `src/client/move_cmd.rs` if needed) | `t-rex move` |
| `tests/attach.rs`, unit tests in the files above, `tests/init.rs` (usage line only) | tests 1–13 |
| `docs/ui-protocol.md`, `README.md`, `CHANGELOG.md` | as Change |

## Contract readers

- UI protocol (`docs/ui-protocol.md`): new requests `pane_front` and `move`; readers are the server's dispatch
  (`src/server/session.rs:1651-1767`) and the client loop (`src/client/attach.rs`); an old client never sends them; an
  old server answers an unknown `t` with its existing error, which the client treats as `null` (start folder; `Move`).
- `settings.json` `new_pane_folder`: writer `src/settings.rs` save, readers `src/settings.rs` load and
  `src/client/attach.rs:109-110`, `:200`; a file with `current` read by an older t-rex gets today's message.
- `T_REX_PANE`: writer the server at pane start; new reader `t-rex move`.
- Usage line: `src/main.rs`; reader `tests/init.rs` `init_usage_errors`.

## What NOT to do

- Do not read a program's name or folder from its output (titles, OSC 7): only from the process table.
- Do not search `PATH` or run `ps`/`lsof`; use the system calls of fact 5.
- Do not send Ctrl+H/J/K/L both to the pane and to the focus; one or the other.
- Do not let `t-rex move` change anything but the focus of a client whose focused pane is the one named.
