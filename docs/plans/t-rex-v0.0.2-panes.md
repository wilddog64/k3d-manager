# t-rex v0.0.2 — local panes

**Status:** LANDED — in t-rex v0.0.2; the items view (A2d) is on the t-rex roadmap under Later. Before: DRAFT — rev 4, 2026-12-11 (Claude); Fable blind review of rev 2 (NOT READY, 7 blocking) and Neon blind
review of rev 3a (READY WITH FIXES, 7 blocking, 7 SHOULD, 5 NIT) folded in; operator decisions 2026-12-11 (rev 2:
prefix, copy/paste, image paste, decisions 2-5 "approved"; rev 3: D to v0.0.3, `t-rex attach`, pane clipboard write
off by default, children split; rev 3a: Ctrl+Shift+V image paste on Windows; rev 4: drop `tui-term`, A1 split into
A1a/A1b, "approved for both"); A1a crate proofs done (two findings folded in); A1a spec next; intents come with each child spec
**Paused:** operator, 2026-12-14 ("Yes", to: pause the panes and plan the phone-friendly "waiting on you" version first). Work already landed stays; no new pane child is dispatched until that version is in daily use.
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` cut from `main` at `72edd30` (v0.0.1 merged 2026-12-11, PR #1)
**Previous:** [`t-rex-v0.0.1-live-agent-view.md`](t-rex-v0.0.1-live-agent-view.md) (Later releases section is the source of
this plan; operator quotes there, 2026-12-10)

## Design rules carried from v0.0.1 (operator, 2026-12-10)

1. t-rex owns its interfaces; its code never names k3d-manager, an agent product or a host.
2. t-rex works fully with **no agent configured**. Panes are useful on their own; a missing or broken setting never
   stops t-rex starting or blanks a pane (degrade, do not refuse). Every child has a no-agent test.
3. Agents get **default-deny** tools; the user grants by policy; enforcement sits at a real boundary, never only a
   text filter. (No agent feature ships in v0.0.2; see "Moved to v0.0.3".)
4. A password prompt is **human-only**, decided from terminal state, never from prompt text.

## Goal

`t-rex attach` opens a session of local terminal panes, each a real PTY running the user's shell: split, focus, close,
resize, detach (`prefix d`) and reattach with the shells still running. Each pane's output is contained in its own
emulator; a pane's OSC 7501 status lights its border and feeds the existing item view. Copy and paste are built in and
never cross panes. While a pane is at a **secret** prompt (below), t-rex shows one masked dot per keystroke (setting
to turn off). Plain `t-rex` stays exactly the v0.0.1 viewer and still never writes anything (decision 3).

## Terminal states (Fable B2: "ECHO off" alone is not a password signal)

Shells (zsh ZLE, bash readline), editors and every full-screen app run with `ECHO` off *and* `ICANON` off, drawing
their own echo. A password prompt reads a whole line without echo. From `tcgetattr` on the PTY master:

| State | Flags | Meaning in v0.0.2 |
|---|---|---|
| `cooked` | `ECHO` on, `ICANON` on | ordinary line input |
| `secret` | `ECHO` off, `ICANON` on | password-style prompt (`sudo`, `ssh` password, `read -s`, `getpass`): masked dots, nothing logged |
| `raw` | `ICANON` off | shell line editor, editor, TUI, and some password prompts (sudo `pwfeedback`, sudo-rs, `systemd-ask-password`): no dots |

Known gap, recorded now: `ssh host` inside a local pane keeps the local PTY `raw`, so a remote `sudo` prompt is
invisible to local termios. v0.0.2 has no agent input, so this only means no dots for a remote prompt. It is a design
input for v0.0.3 (SSH panes, agent input): there the SSH client is t-rex's own, so the remote PTY state must be
obtained another way or such panes are treated as `raw`/human-only.

Mechanism proved (Claude, 2026-12-11, Python `pty.openpty()`, flags cleared on the slave, read on the master): macOS
(m4, Darwin 25.5.0, Python 3.13.6) and Linux (OrbStack kernel 7.2.12, `python:3.12-slim`, Python 3.12.16) both report
the slave's `ECHO` and `ICANON` on the master immediately. (Neon's concern that Linux keeps separate master termios
does not hold on this kernel.) The program matrix is owed by child C before its dispatch.

Detection timing (Neon S6): `tcgetattr` is polled before each keystroke is forwarded, on PTY output, and on a periodic
tick (100-250 ms), because `getpass`/`read -s` often print the prompt before clearing `ECHO`. Masked dots are a client
overlay (status line of the pane), never written into the pane's grid or scrollback (which would leak the length into
copy mode); Backspace decrements to 0; Enter, Ctrl+U, Ctrl+C, Ctrl+D reset to 0; a paste in `secret` state adds its
length and is never logged; the overlay clears when the state leaves `secret`.

## Threat model (first interactive release)

| Asset / power | Threat | Control (each gets a test and a named mutant) |
|---|---|---|
| Pane shells (full user power) | another local user attaches | server: runtime dir `$XDG_RUNTIME_DIR/t-rex/` or `$TMPDIR/t-rex-$UID/` (empty or relative values ignored; fallback `/tmp/t-rex-$UID/`; override `T_REX_RUNTIME_DIR` for tests and long `TMPDIR`) checked by lstat: a directory, no symlink, owned, mode masked with `0o077` == 0 (not the `0o022` mask `config.rs` uses), refused otherwise; socket bound under umask 077 with the previous umask restored right after `bind()` and before any pane spawns (else every pane shell inherits 077); socket 0600 and checked `is_socket()`; peer uid (`getpeereid` / `SO_PEERCRED`) on every accepted connection |
| The user's keystrokes | client connects to an impostor server (Fable B7: another user pre-creates `/tmp/t-rex-$UID/` on Linux without `XDG_RUNTIME_DIR`) | **client** applies the same directory checks and checks the server's peer uid before sending a byte; the server holds a lifetime non-blocking exclusive `flock` on a sibling lock file (`O_NOFOLLOW|O_CLOEXEC`) and only then unlinks a confirmed-stale socket and binds (never an unlocked unlink-then-bind); socket path checked against `sun_path` (103 bytes + NUL on macOS, 107 + NUL on Linux): too long fails closed with a message naming `T_REX_RUNTIME_DIR` |
| The user's real terminal | hostile pane output (escapes, OSC 52, title, queries, colours outside the pane) | each pane's bytes go only into that pane's server-side grid; the client draws cells, never forwards raw bytes; cells cross the UI protocol as data (char, width, attributes), and the client draws them with its own small Ratatui widget (no `tui-term`, decision 2); a new `sanitize::clean_cell` (not `clean`, which collapses whitespace and truncates by char count) drops control and bidi characters, caps combining marks per cell, and clips by display width (`unicode-width`) so wide/combining characters cannot paint outside the pane; title set dropped |
| Query replies (Fable B4) | dropped replies stall shells/vim; answered replies inject attacker-chosen bytes | the pane's emulator answers a fixed allowlist from its own state, into that pane's PTY only: DA1 (`CSI c`), DSR 5 and 6 (`CSI 5n`, `CSI 6n`); never answers title report (`CSI 21 t`), DECRQSS, OSC colour queries, XTGETTCAP or ENQ; never forwards any query to the outer terminal; queries are intercepted in-stream so DSR 6 reports the cursor position at the query's place in the byte stream (`hello ESC[6n world` in one read); replies are written non-blocking with a small per-pane bound, dropped (and rate-limited) when the PTY input is full, so a pane flooding queries without reading cannot block or grow the server (query-flood test in B1) |
| Pane status (OSC 7501) | spoofing, flooding | parsed, length-capped, rate-limited, text through `sanitize.rs`; a pane's OSC 7501 updates only its own pane item (never another pane or a `t-rex/v1` source item) and feeds only `t-rex attach`'s `prefix i` view, never plain `t-rex`; a state t-rex raises itself (`secret` → `blocked`/`auth`) cannot be overridden by the pane's own OSC 7501 |
| Secrets typed at a prompt | shown or logged | in `secret` state: masked dots (count only); human keystrokes are never logged in any state |
| The user's clipboard | a pane reads it, or overwrites it (paste-jacking) | OSC 52 **read** never honoured; OSC 52 **write** from a pane **off by default** (decision 1d); the settings file holds the default and a per-pane toggle (`prefix c`) turns it on for that pane until it closes; border notice; size cap; strict base64 decode (reject whitespace, `?`, non-alphabet, over-cap), target normalised to `c`, **re-encoded** canonically by t-rex before it reaches the outer terminal; writes arriving while detached are dropped, never queued; t-rex's own copy mode is the normal path |
| Paste (Fable S2, Neon B5) | pasted text containing an end marker ends the bracket and runs (including nested `ESC[ESC[201~201~` and C1 `0x9b 201~` / `U+009B 201~`) | every `0x1b`, `0x9b` and `U+009B` is removed from a pasted payload before wrapping (no marker can survive any number of passes); tests: nested marker, C1 forms, positive control of a normal wrapped paste; with bracketed paste off in the pane, a multi-line paste is delivered as-is (documented) |
| Child processes (Fable S1) | inherited fds, signal state, tokens | `CLOEXEC` on every master fd, listener, lock file and log fd (test: a pane child sees only fds 0-2); signal dispositions and mask reset (Rust leaves `SIGPIPE` ignored); pane env from the attaching client plus `TERM` (one fixed value) and a nesting marker; `t-rex attach` refuses to nest |
| Server process | dies with the window, leaks, starves | `t-rex attach` spawns `t-rex serve` without `process_group(0)` and with stdio on `/dev/null`, so its `setsid` succeeds (a process-group leader gets `EPERM`); a direct `t-rex serve` that gets `EPERM` keeps its group and says so; no controlling tty, survives `SIGHUP` when the terminal window closes; reaps children; hangs up panes on exit; keeps draining PTYs while detached or while the client is slow, with bounded client queues |
| Memory | unbounded growth from a pane | caps (numbers in the child specs): scrollback lines × panes, OSC/DCS/APC string length, pane count; resize clamped (rows/cols 1..=1000) |
| UI protocol | old/new binary mismatch, oversized frames, a hung peer | framed; frame length checked against the cap before allocating; version handshake with a timeout, handled per connection so a hung same-uid connection cannot stall PTY draining; a clear error in both directions (older client vs newer server and the reverse); documented in `docs/ui-protocol.md` like `source-protocol.md` |
| Settings file (Neon B7) | tampered or malformed settings weaken a control | loaded with the `config.rs` pattern (lstat, open, fstat, `(dev, ino)`, owned, not group/world-writable, no symlink on file or dir); unsafe or malformed → secure defaults (`clipboard_write` off, `mask_secret_input` on, default prefix) with a status warning, never a refusal to start |
| The user's terminal after a crash | left in raw mode | client panic hook and `SIGTERM`/`SIGHUP`/`SIGINT` handling restore raw mode, alternate screen, mouse capture and bracketed paste (keyboard enhancement flags too, if ever pushed). `SIGKILL` cannot be caught: after `kill -9` the shells and server survive, `reset` restores the terminal, and `t-rex attach` reattaches |

Out of scope here: agent input (v0.0.3), SSH (v0.0.3), network listeners of any kind (none in v0.0.2), Claude Code
hooks (v0.0.5). One attached client at a time in v0.0.2 (a second attach is refused with a message).

## Gates changed (Fable B6, Neon B4) — owned by child A1a

v0.0.1's guards forbid what panes need. A1a edits them, narrowly, in the same commit as the code that needs them:

- `tests/static_scan.rs`: `walk()` switches from basenames to paths relative to `src/` and checks `BANNED` per file
  (today it concatenates all files and keeps only `file_name()`, so it cannot tell `src/server/` from `src/client/`);
  `UnixStream`/`UnixListener`/`std::os::unix::net` and `rustix::net` / `nix::sys::socket` allowed only in the
  server and client socket modules; `INET`, `INET6`, `Inet`, `Inet6`, `SocketAddrV4`, `SocketAddrV6`, `std::net`
  and TCP/UDP types banned everywhere; `Command` allowed in `src/source.rs`, the pty module, the server-launcher module
  (`Command::new(current_exe())` for `t-rex attach`) and (B2) the clipboard module; `"sh"`, `"bash"` and `"-c"` stay
  banned (the shell is `$SHELL` or the passwd entry, never a literal); `#![forbid(unsafe_code)]` stays.
- `deny.toml`: `tokio` and `socket2` stay banned unless the crate proof shows they are unavoidable (then a named
  exception with the reason).
- Crate proof before A1a's dispatch (prove-external-behaviour rule), at pinned versions, macOS and Linux: the PTY,
  termios and peer-credential crate(s) (`rustix` / `nix` / `pty-process` / `portable-pty`) keep `forbid(unsafe_code)`
  in t-rex (setsid/controlling-tty done inside the crate, not via our `pre_exec`), pass the `deny.toml` licence list,
  and cover, without our own `unsafe`: `setsid`, controlling tty, `flock`, `getpeereid`/`SO_PEERCRED` on both the
  accepted server fd and the connected client fd, `getpwuid` (shell fallback), `tcgetattr` on a master fd,
  `TIOCSWINSZ`, `SIGTERM`/`SIGHUP` handling; and that spawned children get `SIGPIPE` reset to default, an empty signal
  mask and `CLOEXEC` on the master fd (Rust leaves `SIGPIPE` ignored, and we cannot use `pre_exec`).
- `vt100` proof (Neon B3): in-stream interception of `CSI c`/`CSI 0c`/`CSI 5n`/`CSI 6n` with the cursor position at the
  query's place in the stream (callbacks, or feeding the parser up to each query); unhandled OSC (52, 7501) access;
  OSC, DCS, APC, PM and SOS buffer bounds; bracketed-paste, application-cursor and mouse-mode state. If `vt100` cannot
  intercept in-stream, the alternative crate is chosen before A1a, not during B1.
- **Crate proof result (Claude, 2026-12-11; evidence `docs/assets/2026-12-11-t-rex-a1a-crate-proof.txt`, m4 macOS
  Darwin 25.5.0 and Linux `rust:1-slim` on OrbStack kernel 7.2.12, toolchain 1.100.1, crate under
  `#![forbid(unsafe_code)]`, `cargo deny` with t-rex's `deny.toml` green, no `tokio`/`socket2`, 44 crates):**
  chosen pins `vt100 =0.18.1` **with `default-features = false`**, `pty-process =0.5.4` (no `async` feature),
  `nix =0.32.0` (features `term`, `socket`, `process`, `fs`, `user`, `signal`, `ioctl`), `signal-hook =0.4.6`,
  `unicode-width =0.2.3`. Proved on both OSes:
  - `vt100` `Callbacks`: `CSI 6n` reaches `unhandled_csi` with the live `Screen`, cursor at the query's place
    (`hello ESC[6n world` → `(0,5)`); `CSI c`, `0c`, `5n`, `21t` reach it too (vt100 answers nothing); OSC 52 write →
    `copy_to_clipboard`, OSC 52 query → `paste_from_clipboard`, OSC 7501 → `unhandled_osc`, title → `set_window_title`;
    bracketed-paste, application-cursor and mouse-mode state readable; cells readable for serialisation.
  - **Finding 1:** `vt100`'s default `std` feature turns on `vte/std`, which buffers an OSC **without limit** (a 10 MiB
    OSC arrived whole). With `default-features = false` the OSC is capped at 1024 bytes and every other check still
    passes. A1b pins it that way and carries the 10 MiB OSC test as a guard (a dependency turning `std` back on goes
    red). Consequence: a pane's OSC 52 write is limited to about 760 bytes of text (1024 base64 bytes less the
    prefix); fine for the off-by-default pane path, while t-rex's own copy mode has no such limit. DCS, APC, PM and SOS
    strings of 10 MiB are consumed without buffering and text after them renders.
  - `pty-process`: child is a session leader with a controlling tty (`setsid` + `TIOCSCTTY` in the crate's own
    `pre_exec`); master fd `CLOEXEC`; child sees only fds 0-2; `tcgetattr` on the master works; SIGPIPE is default in a
    non-Rust child (std `Command` resets it).
  - **Finding 2:** the child **inherits the spawning thread's blocked-signal mask** (neither std nor `pty-process`
    resets it, and we cannot use `pre_exec`). Control: spawning from a thread with an empty mask gives the child an
    empty mask. Rule for A1b: panes are spawned from a thread that never blocks signals (signal handling uses
    `signal-hook` flags, which install handlers and block nothing), and a test asserts a non-Rust child's mask is
    empty.
  - Sockets: umask 077 around `bind()` then restored (socket `0700`, `is_socket`); peer uid via `getpeereid` (macOS)
    and `SO_PEERCRED` (Linux) on both the accepted and the connected fd; `flock` exclusive non-blocking (second holder
    gets `EAGAIN`), lock fd `CLOEXEC`, `O_NOFOLLOW` refuses a symlinked lock file; `sun_path` limit 103 bytes on macOS,
    107 on Linux (std error "path must be shorter than SUN_LEN"); `setsid` succeeds when spawned without
    `process_group(0)` and gets `EPERM` with it; `getpwuid` shell; SIGTERM/SIGHUP via `signal-hook` flags with no
    `unsafe`; `unicode-width` gives wide 2, combining 0.
- CI is `ubuntu-latest` only and this code differs on macOS: add a `macos-latest` job; if private-repo minutes forbid
  it, a recorded m4 gate run per child (fmt, clippy, test, deny, with host and date) stands in, and Acceptance says
  "macOS CI job or recorded m4 gate run".

## Children

**Re-scope (operator, 2026-12-21):** "we should come back to focus ai command center idea but allow some light way tmux function, those basic keyboard movement. the main idea should focus on how t-rex can present the command flow between agents and I. we need some terminal function but should not be too complicate as you can execute most of the commands except some sudo commands. what do you think?" — then "yes" to Claude's proposal: trim A2b-4 to the current folder only; vim navigation, `t-rex move`, copy mode, windows, zoom and layout templates parked; v0.0.3 = read-only flow view (needs-you list, running agents and their last messages, events line); v0.0.4 = answer approvals in t-rex and the one-time window for sudo and passwords (child C). t-rex is the AI command center first; the terminal stays light (split, focus keys, close, prefix, detach).

| Child | Scope | Depends on |
|---|---|---|
| **Z — v0.0.1 review follow-ups** | Neon review of PR #1 (5 SHOULD + nits). **LANDED** t-rex `d6ebfd6` (2026-12-11). Spec: [`t-rex-v0.0.2-child-z-v001-review-followups.md`](t-rex-v0.0.2-child-z-v001-review-followups.md) | — |
| **A1a — gates, socket, protocol** | gates changed (above), crate proofs; runtime-dir and peer checks on both sides, lock file, `sun_path` and `T_REX_RUNTIME_DIR`; framed UI protocol with handshake and timeouts + `docs/ui-protocol.md`; tested headless with a test client | Z |
| **A1b-1 — PTY server and panes** | [`a1b1`](t-rex-v0.0.2-child-a1b1-server-panes.md): `t-rex serve` (internal) owns PTYs; daemonisation, fd/signal hygiene, `$SHELL` resolution; server-side `vt100` grid per pane with scrollback cap; request/reply protocol with split snapshots; per-pane input writers; one reaper; draining while detached; headless pane tests | A1a |
| **A1b-2 — live updates** | pushed `rows` updates (16 ms coalescing, per-client row hashes), per-client updater, bounded update queue, `needs_full` slow-client recovery | A1b-1 |
| **A2 — UI client** | `t-rex attach` (start or join the one session; usage line appends `| t-rex attach` after the existing prefix so `tests/init.rs` `init_usage_errors` passes untouched); `t-rex attach` never refuses because `sources.json` is missing, broken or unsafe (the error shows in `prefix i`), plain `t-rex` keeps v0.0.1 behaviour; the cell widget (decision 2); layout, split, focus, close, resize (`TIOCSWINSZ`, clamped); prefix key (default Ctrl+B, configurable, validated: a control key, not Enter/`Ctrl+M`, `Ctrl+J`, Tab/`Ctrl+I`, Esc/`Ctrl+[` or Ctrl+V; twice = literal); key-to-bytes encoder honouring application cursor/keypad modes (crossterm delivers parsed events); Windows Terminal setup line for image paste (decision 1c); detach/reattach; panic-hook terminal restore; the v0.0.1 items view reachable by `prefix i` (its keys work only there; `q`/`Esc` close it back to the panes, never exit `t-rex attach`); Windows Terminal setup line for image paste (decision 1c); version `0.0.2` in `Cargo.toml` | A1b |
| **B1 — containment** | hostile-output tests with recorded corpora (real captures, host and date); query-reply allowlist; title drop; OSC 52 read never, write off by default (B1 emits the canonical OSC 52 to the outer terminal, the positive control; B2 adds the local-tool fallback); OSC/DCS/APC caps; OSC 7501 per pane (border + item view, not overridable by pane for t-rex-raised states); sanitize + width clipping of cell text | A2 |
| **B2 — copy and paste** | **back in v0.0.2, with scroll back, after A2c and A2d and before the flow view** (operator, 2026-12-23, "that's what I want", to the question whether scroll back and copy mode go ahead of the flow view; it was in v0.0.5 since 2026-12-22); model: the accepted mock-up, last version `3d32d20e` (`docs/assets/2026-12-21-trex-copy-windows-zoom-mockup.html`); key wish (operator, 2026-12-22): "the copy mode as ctrl+a ]", so prefix `]` opens copy mode; copy mode (keyboard over scrollback) and mouse drag, confined to one pane; mouse capture forwards events to panes that enabled mouse mode; copy to the local clipboard: OSC 52 to the outer terminal where it works, else `/usr/bin/pbcopy` (absolute) or `wl-copy`/`xclip` from fixed trusted paths (never a `PATH` search), stdout/stderr to `/dev/null`, with a timeout (`xclip` forks a background selection owner), run by the **client**, never the long-lived server; detection and fallback order; paste end-marker stripping; copy keeps or removes newlines (section "Copy and newlines") | B1 |
| **C — secret prompts and masked dots** | **proof first** on macOS (m4) and Linux (Ubuntu VM or ACG): `ECHO`, `ICANON`, `tcgetpgrp` for idle zsh, idle bash, vim, `sudo`, sudo `pwfeedback`, `ssh` password prompt, `read -s`, Python `getpass`, remote `sudo` inside `ssh` (host, date, versions); then the three-state classifier, masked dots in `secret` (setting `mask_secret_input`, default on), `secret` raises a `blocked`/`auth` item, canary test that a typed secret appears nowhere (client output, server stderr, every file under state and runtime dirs) | B1 (pane rendering) |

Order now (operator, 2026-12-23): A2c → A2d → scroll back → B2 → v0.0.2 release → tab pages ([`t-rex-v0.0.3-tab-pages.md`](t-rex-v0.0.3-tab-pages.md), operator, 2026-12-23) → auto save and templates ([`t-rex-v0.0.3-saved-layout.md`](t-rex-v0.0.3-saved-layout.md), operator, 2026-12-24) → flow view (all v0.0.3). **B2 in five parts (operator, 2026-12-24, "sure"):** in v0.0.2: 1 copy mode with moves, 2 select and copy (`v`, `V`, `y`, `Enter`, `Y`), 3 mouse drag copies; first in v0.0.3, before the tab pages: 4 word moves and jumps, 5 search and copy of all matches. The copy uses OSC 52, proven from the m4 over ssh to iTerm2 3.7.10 on the m2 (2026-12-24). B2 also gets the child [`b2m`](t-rex-v0.0.2-child-b2m-focus-follows-mouse.md), the focus follows the mouse (operator, 2026-12-23). To settle in the B2 spec: B2 depends on B1 in the table above, and B1 has no spec yet, so the spec says which parts of B1 come first; child C (secret prompts) is in v0.0.4, so B2 comes before C; the version number in A2d is set at the release.
The order before that: Z (landed) → A1a → A1b-1 → A1b-2 → A2 → B1 → C → B2 (C and B2 share the client input handler, renderer and protocol, so
they run one after the other; C first, because rule 4 matters more than copy mode). One dispatch per file. Each child
updates `README.md` and `CHANGELOG.md` for its own change; A2 bumps the version.
README exception (Claude, 2026-12-12): A1b-2b-1a, A1b-2b-1b and A1b-2b-1c add protocol features with no command-line surface and write no
README line. The rows child (A1b-2b-2) writes one README line for the whole live-updates feature.

**Copy and newlines (operator, 2026-12-21: "the copy text should hav an option to remove or keep newline"):** part of B2.
A line that is longer than the pane and continues on the next row is one line: copy never puts a newline there
(vt100 0.18.1 `Screen::row_wrapped`; the server must send that mark for each row, it does not today). For real newlines
the user has both ways: keep them, or remove them and join the lines with one space. In copy mode `y` keeps them
(default) and `Shift+Y` joins the lines (operator, 2026-12-21: "Three lines (Recommended)").

**A2 split (operator, 2026-12-20: "Approve 4 children (Recommended)"):** A2 held about 10 behaviours; the v1.51.0 retro allows at most 3 per build. Children, built in this order, each with its own spec, Neon review and intents:
- **A2a** — `t-rex attach` starts or joins the one session; the cell widget draws one pane; keys go to it; detach and reattach; the terminal is restored (panic hook, signals); usage line.
- **A2b** — split, focus, close, resize (`TIOCSWINSZ`, clamped).
- **A2c** — spec: [`t-rex-v0.0.2-child-a2c-keys-paste-command-text.md`](t-rex-v0.0.2-child-a2c-keys-paste-command-text.md), split in A2c-1 keys, A2c-2 paste, A2c-3 key text (the settings file and the prefix key landed in A2b-3b; the paste guard removes the characters U+001B and U+009B, not the byte `0x9b`, which is part of Chinese characters). First scope: settings file (prefix key, validated; twice = literal), key encoder for application cursor and keypad modes, byte 0x16 unchanged, bracketed-paste guard.
  - **Show the command key (operator, 2026-12-21: "I suggest satus bar can show shotcut key press so we know what happen easy to debug and show you"):** after the prefix, the status row shows the keys and what they did, for example `^A |  split right`, or `^A q  no command`. Only command keys after the prefix, never keys that go to a pane (threat model: human keystrokes are never shown or logged). Child of A2c or its own child when A2c is written (at most 3 behaviours per build). Open for the spec: how long the text stays.
- **A2e** — zoom on prefix `z` (operator, 2026-12-22): [`t-rex-v0.0.2-child-a2e-zoom.md`](t-rex-v0.0.2-child-a2e-zoom.md); client only, can be built before A2b-4.
- **A2d** — moved to v0.0.3, with the flow view (operator, 2026-12-25, "yes" to "May I move A2d to v0.0.3, set t-rex to version 0.0.2 on its release branch, and start Neon's review?"): items view by `prefix i` (`q`/`Esc` back to panes), `sources.json` never blocks `attach`, Windows Terminal setup line. The version `0.0.2` is set (t-rex `c0c4bc1`).

## Moved to v0.0.3: agent input (former child D; decision 4, operator 2026-12-11)

Fable B1: an agent running as the user can connect to the UI socket (peer uid passes), read the token in
`policy.json`, rewrite the policy it owns and edit the keystroke log, so those controls are text-only. Agent input
returns in v0.0.3 designed around a real boundary, with SSH. Requirements carried there:
- the agent process runs under an OS sandbox that denies the UI socket, the config dir and the state dir; an
  unsandboxed same-uid agent is out of scope and the docs say so; test that the agent socket reaches no UI operation;
- tokens stored hashed; `policy.json` 0600 (unreadable by others), loaded with the `config.rs` pattern (lstat, open,
  fstat, `(dev, ino)`), re-read per agent connection; tokens never in argv or env;
- agent input only in `cooked` state; `raw` needs an explicit per-pane `raw_input` grant with documented residual risk;
- type-ahead race (Fable B3): one line per send, byte cap, termios re-read immediately before each write, refuse while
  earlier agent bytes are unconsumed; test where the child reads a line, clears `ECHO` and reads again;
- answerable patterns: granted pane AND `cooked` AND anchored match on the cursor line, linear-time regex; hostile output
  can forge a match (documented residual);
- keystroke log `$XDG_STATE_HOME/t-rex/agent-input.log` (decision 5): `O_NOFOLLOW|O_APPEND`, 0600 in a 0700 dir,
  escaped keys, 30 days, pruned by t-rex at start; screen reads return the visible screen only, never scrollback.

## Decisions (operator)

1. **Prefix key — decided (2026-12-11):** t-rex runs directly in a terminal emulator (iTerm, Terminal, Windows
   Terminal through WSL, Linux terminals), not inside tmux, so "either Ctrl-A or Ctrl-B should be fine as long as we
   allow users to redefine that key". Default **Ctrl+B**, configurable; twice sends a literal Ctrl+B. Outside copy
   mode every key except the prefix goes to the focused pane.
1b. **Copy and paste — decided (2026-12-11):** built in (outer-terminal selection spans pane borders; `cp-srv.sh`
   serves the Mac clipboard on the remote loopback through `ssh -R`, readable by any process there). In v0.0.3 SSH
   panes are drawn locally, replacing `cp-srv.sh`.
1c. **Image paste — decided (2026-12-11: "the ctrl+v paste the image"):** v0.0.2 never binds Ctrl+V: when the byte
   0x16 arrives, t-rex passes it to the focused pane unchanged (whether the outer terminal sends it is the terminal's
   choice: Windows Terminal and Linux terminals bind Ctrl+V/Ctrl+Shift+V to paste).
   **Windows (operator, 2026-12-11):** "for ctrl+v that copies image, we want to use ctrl+shift+v on windows as ctrl+v
   is copy text on windows". **Proved (Claude, 2026-12-11)** on m4: VirtualBox 7.2.22, Windows 11 build 26200 ARM64
   (`stromweld/windows-11` box), Windows Terminal 1.18.10301.0; a native probe with `ENABLE_VIRTUAL_TERMINAL_INPUT`
   (the console mode `wsl.exe` uses, so it sees the bytes a WSL app sees) inside Windows Terminal; keys pressed as
   hardware scancodes (`VBoxManage keyboardputscancode`), clipboard holding `CLIPMARK`:
   - default bindings: Ctrl+V **and** Ctrl+Shift+V are both Windows Terminal's paste (app receives
     `ESC[200~CLIPMARK ESC[201~`); the key never reaches the app;
   - with Ctrl+Shift+V unbound (`{ "command": "unbound", "keys": "ctrl+shift+v" }` in `actions`): Ctrl+V still pastes
     text, Ctrl+Shift+V arrives as the single byte `0x16` in legacy mode;
   - kitty keyboard protocol (`CSI > 1 u`, `CSI > 31 u`) is ignored by 1.18; win32-input-mode (`CSI ? 9001 h`) reports
     Ctrl+Shift+V with modifiers (`CSI 86;47;22;1;24 _`).
   So t-rex needs **no remap and no modifier decoding**: after the one Windows Terminal setting, Ctrl+Shift+V is the
   byte `0x16`, which t-rex already passes to the focused pane unchanged, and the app there reads the clipboard image;
   Ctrl+V reaches t-rex as a bracketed paste, which goes to the focused pane as text. The plan's `image_paste_key`
   setting is dropped; A2's setup doc gives the Windows Terminal line. Still owed (real Windows with WSL2, operator):
   the same bytes through `wsl.exe` on a current Windows Terminal, and an app in WSL reading a clipboard image.
   v0.0.3 SSH panes: `prefix v`
   uploads the clipboard image over the pane's SSH connection to an owner-only remote dir and types the path; human
   keypress only, never in agent panes.
1d. **Pane clipboard write — decided (2026-12-11):** OSC 52 write from a pane is **off by default**, a per-pane setting
   turns it on (per-host for SSH in v0.0.3); read is never allowed.
2. **Terminal emulator crate — accepted (2026-12-11), refined in rev 4 (operator, 2026-12-11: "approved for both"):** `vt100`, pinned, on the
   server. `tui-term` is **dropped** (Neon B2): it renders a `vt100::Screen` directly, which needs the emulator in the
   client and bypasses `clean_cell` and width clipping; instead cells cross the UI protocol and a small client widget
   draws them. Proofs before A1a: see "Gates changed".
3. **Commands and lifetime — decided (2026-12-11):** `t-rex` stays the v0.0.1 viewer. `t-rex attach` starts or joins the
   one session; the server exits when its last pane closes; `t-rex serve` is internal/scripts. A client newer than the
   server gets a version error and a hint.
4. **Agent input — decided (2026-12-11):** moved to v0.0.3 (above).
5. **Keystroke log — accepted (2026-12-11):** carried to v0.0.3 with the details above.
6. **Children split — decided (2026-12-11), refined in rev 4 (operator, 2026-12-11: "approved for both"):** A1 split into A1a/A1b (Neon S2: A1
   held 6-7 subsystems); C before B2. A1b split into A1b-1 and A1b-2 after its reviews (operator, 2026-12-11:
   "approved"; Fable S10: three modules, a concurrency design and a protocol were too much for one worker run).
7. Settings file (new contract, named in A2's spec): prefix, `mask_secret_input`, `clipboard_write`,
   scrollback lines.

## Acceptance (sketch — each child spec carries the full YAML)

"Red on pre-fix" for new code means the implementation with the named control removed: one mutant per threat-model row,
listed by name in the child spec. Each "has no effect" test is paired with a positive control.

- must: with no agent and no settings file, `t-rex attach`, split, detach/reattach and OSC 7501 all work; a malformed
  settings file falls back to defaults with a status message.
- must: plain `t-rex` and `t-rex --once` behave as v0.0.1 and create no socket, directory or process.
- must_not: the server uses a runtime dir that is a symlink, not the user's, or wider than 0700 (tested through the check
  function with an injected uid, as `config.rs` `check_perms(&meta, uid)` allows; wider modes tested for real).
- must_not: the client sends input to a socket whose directory or peer is not the user's.
- must_not: a byte sequence from one pane changes the user's real terminal or reaches another pane: asserted on the
  bytes the client writes to its terminal (backend into a buffer) against a fixed sequence allowlist, with a cross-pane
  canary. Positive control: a title sequence is consumed and visible text still renders.
- must_not: a query reply contains bytes the pane chose. Positive control: DA1 and DSR 6 are answered.
- must_not: any pane obtains the clipboard (OSC 52 query answered: no bytes back to the pane PTY, nothing to the outer
  terminal), or writes it with `clipboard_write` off. Positive control: write emitted when on.
- must_not: a typed character in `secret` state is printed or logged (canary search of client output, server stderr,
  state and runtime dirs).
- must_not: a paste containing `ESC [ 201 ~` ends the bracket early.
- must: a selection never includes text from another pane; paste reaches only the focused pane; byte 0x16 received is
  delivered to the focused pane unchanged (as an app that reads the clipboard on Ctrl+V expects).
- must_not: a settings file that is unsafe or malformed weakens a control (secure defaults apply).
- evidence (live, operator): on m4 in iTerm2 and Terminal.app: split, detach, close the window, reattach; copy works in
  both; `read -s` and `python3 -c 'import getpass; getpass.getpass()'` show dots (`secret`); `sudo -v` shows only
  sudo's own `*` from `pwfeedback`, no t-rex dots (`raw`, negative control); terminal restored after detach, after
  `kill <pid>` and after closing the window; after `kill -9` of the client, `reset` then `t-rex attach` finds the
  shells alive; Ctrl+V image paste in a local pane. On Linux (Ubuntu VM): the same minus Terminal.app. On Windows
  (operator, real machine with WSL2): with the Windows Terminal setup line, Ctrl+Shift+V in a t-rex pane pastes an
  image into an app that reads the clipboard on Ctrl+V, and Ctrl+V pastes text. Offline (Claude): `cargo deny`,
  static scan, and the macOS CI job or recorded m4 gate run, green on each child.

## Review history

- rev 1-2, 2026-12-11: drafted; operator decisions on prefix, copy/paste, image paste, decisions 2-5.
- rev 4a, 2026-12-11: A1a crate proofs (macOS + Linux): pins chosen; `vt100` must drop default features (unbounded OSC);
  spawn panes from a thread with an empty signal mask.
- rev 4, 2026-12-11: Neon blind review of rev 3a (READY WITH FIXES). B1 → live checks fixed (`kill -9` cannot
  restore; m4 `sudo` is `raw` under `pwfeedback`, so dots are checked with `read -s`/`getpass`); B2 → `tui-term`
  dropped, `clean_cell`; B3 → crate proofs extended (Linux master termios proved by Claude on OrbStack, Neon's concern
  did not hold); B4 → static scan per-file paths, raw socket APIs banned, launcher module; B5 → all ESC/C1 removed
  from pastes; B6 → bounded non-blocking query replies; B7 → settings-file row. SHOULD: socket details, A1 split,
  `setsid` EPERM, OSC 52 detail, dots overlay and polling, CI wording, `sources.json` degrade. NITs taken.
  Neon's `image_paste_key` items were already moot (dropped in rev 3b).
- rev 3a, 2026-12-11: operator: image paste on Windows uses Ctrl+Shift+V (decision 1c).
- rev 3b, 2026-12-11: Windows Terminal probe on a VirtualBox Windows 11 VM: Ctrl+Shift+V unbound arrives as 0x16; `image_paste_key` dropped.
- rev 3, 2026-12-11: Fable blind review (NOT READY; B1-B7, S1-S10, nits). B1/B3/S10 → agent input moved to v0.0.3
  with requirements; B2 → three terminal states; B4 → reply allowlist; B5 → server-side grid in A1 and crate proofs;
  B6 → "Gates changed"; B7 → client-side checks; S1 → threat rows; S2 → paste row; S3 → clipboard detail, write off;
  S4 → key wording, items view behind `prefix i`, WSL only on Windows; S5 → `t-rex attach`; S6 → split, macOS CI;
  S7/S8/S9 → Acceptance; nits N-a..N-e taken. Child Z landed.
