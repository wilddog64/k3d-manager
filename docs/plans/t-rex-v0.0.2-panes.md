# t-rex v0.0.2 — local panes

**Status:** DRAFT — rev 3, 2026-12-11 (Claude); Fable blind review of rev 2 folded in (NOT READY, 7 blocking, all
addressed below); operator decisions 2026-12-11 (rev 2: prefix, copy/paste, image paste, decisions 2-5 "approved";
rev 3: D to v0.0.3, `t-rex attach`, pane clipboard write off by default, children split A1/A2/B1/B2/C); Neon plan
review next; intents come with each child spec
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

Fable probed the mechanism on m4 (macOS 26.5.2, 2026-12-11, Python `pty.openpty()`): `tcgetattr` on the master
tracks the slave's `ECHO` and `ICANON`. Linux proof and the program matrix are owed by child C before its dispatch.

## Threat model (first interactive release)

| Asset / power | Threat | Control (each gets a test and a named mutant) |
|---|---|---|
| Pane shells (full user power) | another local user attaches | server: runtime dir `$XDG_RUNTIME_DIR/t-rex/` or `$TMPDIR/t-rex-$UID/` checked by lstat (no symlink, owned, 0700, refused otherwise); bind under umask 077, socket 0600; peer uid (`getpeereid` / `SO_PEERCRED`) on every connection |
| The user's keystrokes | client connects to an impostor server (Fable B7: another user pre-creates `/tmp/t-rex-$UID/` on Linux without `XDG_RUNTIME_DIR`) | **client** applies the same directory checks and checks the server's peer uid before sending a byte; stale socket replaced under an `flock` lock file, never unlink-then-bind; socket path checked against `sun_path` (104 bytes on macOS) |
| The user's real terminal | hostile pane output (escapes, OSC 52, title, queries, colours outside the pane) | each pane's bytes go only into that pane's server-side grid; the client draws cells, never forwards raw bytes; cell text passes through `sanitize.rs` and is clipped by display width so wide/combining characters cannot paint outside the pane; title set dropped |
| Query replies (Fable B4) | dropped replies stall shells/vim; answered replies inject attacker-chosen bytes | the pane's emulator answers a fixed allowlist from its own state, into that pane's PTY only: DA1 (`CSI c`), DSR 5 and 6 (`CSI 5n`, `CSI 6n`); never answers title report (`CSI 21 t`), DECRQSS, OSC colour queries, XTGETTCAP or ENQ; never forwards any query to the outer terminal |
| Pane status (OSC 7501) | spoofing, flooding | parsed, length-capped, rate-limited; a state t-rex raises itself (`secret` → `blocked`/`auth`) cannot be overridden by the pane's own OSC 7501 |
| Secrets typed at a prompt | shown or logged | in `secret` state: masked dots (count only); human keystrokes are never logged in any state |
| The user's clipboard | a pane reads it, or overwrites it (paste-jacking) | OSC 52 **read** never honoured; OSC 52 **write** from a pane **off by default** (decision 1d), per-pane `clipboard_write` setting, border notice, size cap, strict base64; t-rex's own copy mode is the normal path |
| Paste (Fable S2) | pasted text containing `ESC [ 201 ~` ends the bracket and runs | end marker stripped from the payload before wrapping; with bracketed paste off in the pane, a multi-line paste is delivered as-is (documented) |
| Child processes (Fable S1) | inherited fds, signal state, tokens | `CLOEXEC` on every master fd, listener and log fd (test: a pane child sees only fds 0-2); signal dispositions and mask reset (Rust leaves `SIGPIPE` ignored); pane env from the attaching client plus `TERM` (one fixed value) and a nesting marker; `t-rex attach` refuses to nest |
| Server process | dies with the window, leaks, starves | `setsid`, no controlling tty, survives `SIGHUP` when the terminal window closes; reaps children; hangs up panes on exit; keeps draining PTYs while detached or while the client is slow, with bounded client queues |
| Memory | unbounded growth from a pane | caps (numbers in the child specs): scrollback lines × panes, OSC/DCS/APC string length, pane count; resize clamped (rows/cols 1..=1000) |
| UI protocol | old/new binary mismatch, oversized frames | framed, length-capped, version handshake (a newer client against an older server gets a clear error); documented in `docs/ui-protocol.md` like `source-protocol.md` |
| The user's terminal after a crash | left in raw mode | client panic hook and signal handling restore raw mode, alternate screen, mouse capture and bracketed paste |

Out of scope here: agent input (v0.0.3), SSH (v0.0.3), network listeners of any kind (none in v0.0.2), Claude Code
hooks (v0.0.4). One attached client at a time in v0.0.2 (a second attach is refused with a message).

## Gates changed (Fable B6) — owned by child A1

v0.0.1's guards forbid what panes need. A1 edits them, narrowly, in the same commit as the code that needs them:

- `tests/static_scan.rs`: `UnixStream`/`UnixListener`/`std::os::unix::net` allowed only in `src/server/` and
  `src/client/` socket modules; `Command` allowed in `src/source.rs`, the pty module and (B2) the clipboard module;
  `"sh"`/`"bash"` stay banned (the shell is `$SHELL` from the environment or the passwd entry, never a literal);
  `std::net`/TCP stay banned everywhere; `#![forbid(unsafe_code)]` stays.
- `deny.toml`: `tokio` and `socket2` stay banned unless the crate proof shows they are unavoidable (then a named
  exception with the reason).
- Crate proof before A1's dispatch (prove-external-behaviour rule), at pinned versions, macOS and Linux: the PTY,
  termios and peer-credential crate(s) (`rustix` / `nix` / `pty-process` / `portable-pty`) keep `forbid(unsafe_code)`
  in t-rex (setsid/controlling-tty done inside the crate, not via our `pre_exec`), pass the `deny.toml` licence list,
  and expose `getpeereid`/`SO_PEERCRED` and `tcgetattr` on a master fd.
- CI is `ubuntu-latest` only and this code differs on macOS: add a `macos-latest` job (or, if minutes forbid, a
  recorded m4 gate run per child).

## Children

| Child | Scope | Depends on |
|---|---|---|
| **Z — v0.0.1 review follow-ups** | Neon review of PR #1 (5 SHOULD + nits). **LANDED** t-rex `d6ebfd6` (2026-12-11). Spec: [`t-rex-v0.0.2-child-z-v001-review-followups.md`](t-rex-v0.0.2-child-z-v001-review-followups.md) | — |
| **A1 — pane server, PTY, socket, protocol** | gates changed (above) and crate proofs; `t-rex serve` (internal) owns PTYs; server and client runtime-dir/peer checks, lock file, `sun_path` check; framed UI protocol with version handshake + `docs/ui-protocol.md`; minimal server-side grid per pane (Fable B5: needed for splits and reattach repaint; uses the decision-2 crate); daemonisation, fd/signal hygiene; tested **headless** with a test client | Z |
| **A2 — UI client** | `t-rex attach` (start or join the one session); layout, split, focus, close, resize (`TIOCSWINSZ`, clamped); prefix key (default Ctrl+B, configurable, validated: a control key, not Enter/Esc/Ctrl+V; twice = literal); key-to-bytes encoder honouring application cursor/keypad modes (crossterm delivers parsed events); Windows Terminal setup line for image paste (decision 1c); detach/reattach; panic-hook terminal restore; the v0.0.1 items view reachable by `prefix i` (its keys `q`/`r` work only there) | A1 |
| **B1 — containment** | hostile-output tests with recorded corpora (real captures, host and date); query-reply allowlist; title drop; OSC 52 read never, write off by default; OSC/DCS/APC caps; OSC 7501 per pane (border + item view, not overridable by pane for t-rex-raised states); sanitize + width clipping of cell text | A2 |
| **B2 — copy and paste** | copy mode (keyboard over scrollback) and mouse drag, confined to one pane; mouse capture forwards events to panes that enabled mouse mode; copy to the local clipboard: OSC 52 to the outer terminal where it works, else `/usr/bin/pbcopy` (absolute) or `wl-copy`/`xclip` (resolution rule in the spec), run by the **client**, never the long-lived server; detection and fallback order; paste end-marker stripping | B1 |
| **C — secret prompts and masked dots** | **proof first** on macOS (m4) and Linux (Ubuntu VM or ACG): `ECHO`, `ICANON`, `tcgetpgrp` for idle zsh, idle bash, vim, `sudo`, sudo `pwfeedback`, `ssh` password prompt, `read -s`, Python `getpass`, remote `sudo` inside `ssh` (host, date, versions); then the three-state classifier, masked dots in `secret` (setting `mask_secret_input`, default on), `secret` raises a `blocked`/`auth` item, canary test that a typed secret appears nowhere (client output, server stderr, every file under state and runtime dirs) | B1 (pane rendering) |

Order: Z (landed) → A1 → A2 → B1 → B2 and C (disjoint files; C may run beside B2). One dispatch per file.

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
2. **Terminal emulator crate — accepted (2026-12-11):** `vt100` + `tui-term`, pinned. Before A1 (Fable B5), prove at
   pinned versions: `tui-term` builds against `ratatui =0.30.2` and the chosen `vt100`; `vt100` exposes unhandled
   OSCs (OSC 52 and 7501; else a second `vte` pass); its OSC/DCS buffer limits; bracketed-paste, application-cursor and
   mouse-mode state. `vt100` generates no query replies; B1 writes them.
3. **Commands and lifetime — decided (2026-12-11):** `t-rex` stays the v0.0.1 viewer. `t-rex attach` starts or joins the
   one session; the server exits when its last pane closes; `t-rex serve` is internal/scripts. A client newer than the
   server gets a version error and a hint.
4. **Agent input — decided (2026-12-11):** moved to v0.0.3 (above).
5. **Keystroke log — accepted (2026-12-11):** carried to v0.0.3 with the details above.
6. **Children split — decided (2026-12-11):** A1, A2, B1, B2, C (above).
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
- evidence (live, operator): on m4 in iTerm2 and Terminal.app: split, detach, close the window, reattach; copy works in
  both; `sudo -v` shows dots; terminal restored after detach and after `kill -9` of the client; Ctrl+V image paste in
  a local pane. On Linux (Ubuntu VM): the same minus Terminal.app. Offline (Claude): `cargo deny`, static scan and the
  macOS CI job green on each child.

## Review history

- rev 1-2, 2026-12-11: drafted; operator decisions on prefix, copy/paste, image paste, decisions 2-5.
- rev 3a, 2026-12-11: operator: image paste on Windows uses Ctrl+Shift+V (decision 1c).
- rev 3b, 2026-12-11: Windows Terminal probe on a VirtualBox Windows 11 VM: Ctrl+Shift+V unbound arrives as 0x16; `image_paste_key` dropped.
- rev 3, 2026-12-11: Fable blind review (NOT READY; B1-B7, S1-S10, nits). B1/B3/S10 → agent input moved to v0.0.3
  with requirements; B2 → three terminal states; B4 → reply allowlist; B5 → server-side grid in A1 and crate proofs;
  B6 → "Gates changed"; B7 → client-side checks; S1 → threat rows; S2 → paste row; S3 → clipboard detail, write off;
  S4 → key wording, items view behind `prefix i`, WSL only on Windows; S5 → `t-rex attach`; S6 → split, macOS CI;
  S7/S8/S9 → Acceptance; nits N-a..N-e taken. Child Z landed.
