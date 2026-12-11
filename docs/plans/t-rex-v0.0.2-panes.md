# t-rex v0.0.2 — local panes, and agents that may answer a prompt they can see

**Status:** DRAFT — rev 2, 2026-12-11 (Claude); prefix key and copy/paste decided by the operator; decisions 2-5 accepted as recommended (operator, 2026-12-11: "approved"); Fable + Neon review next; no intents
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2` cut from `main` at `72edd30` (v0.0.1 merged 2026-12-11, PR #1)
**Previous:** [`t-rex-v0.0.1-live-agent-view.md`](t-rex-v0.0.1-live-agent-view.md) (Later releases section is the source of
this plan; operator quotes there, 2026-12-10)

## Design rules carried from v0.0.1 (operator, 2026-12-10)

1. t-rex owns its interfaces; its code never names k3d-manager, an agent product or a host.
2. t-rex works fully with **no agent configured**. Panes are useful on their own; agent features are opt-in, and a
   missing or broken agent setup never stops t-rex starting or blanks a pane. Every child has a no-agent test.
3. Agents get **default-deny** tools; the user grants by policy; enforcement sits at a real boundary, never only a
   text filter.
4. A password prompt is **human-only**, decided from terminal state, never from prompt text.

## Goal

A t-rex user can split the screen into local terminal panes, each a real PTY running a shell, detach and reattach with
the shells still running, and see each pane's status from OSC 7501. Optionally, an agent the user has granted
"type into pane X" can read that pane's screen and send keystrokes to answer a prompt it can see; t-rex shows and
records those keystrokes, refuses them while the pane's terminal has echo off, and turns that pane into a
`blocked`/`auth` item for the human. While echo is off, t-rex shows one masked dot per keystroke (setting to turn off).

## Threat model (first interactive release)

| Asset / power | Threat | Control (each gets a test and a mutant) |
|---|---|---|
| Pane shells (full user power) | another local user attaches | session socket in an owner-only dir (`$XDG_RUNTIME_DIR/t-rex/` or `$TMPDIR/t-rex-$UID/`, 0700, refused if not owned or wider); socket 0600; peer uid check (`SO_PEERCRED` / `getpeereid`) on every connection |
| The user's real terminal | hostile output in a pane (escape sequences, OSC 52 clipboard write, title set, terminal queries that reply into another pane) | each pane's bytes go only into that pane's emulator grid; t-rex renders cells, never forwards raw bytes; OSC 52, title, and query replies dropped; OSC 7501 parsed, length-capped and rate-limited |
| Secrets typed at a prompt | agent reads or types them | while the pane's termios has `ECHO` off, agent input is refused at the server and the pane's screen is not served to agents; masked dots show length only; keystrokes never logged |
| The user's clipboard | a pane reads it (a copied password leaks to a remote host) or overwrites it silently | OSC 52 **read** (query) is never honoured, for any pane; OSC 52 **write** honoured only for human panes with `clipboard_write` on (default on locally, per-host for SSH in v0.0.3, never for agent panes), shown as a brief border notice, size-capped |
| Destructive confirmations | agent answers `y` to a disk wipe | agent input only where policy grants "type into pane X"; operator-only unless a policy pattern marks the prompt agent-answerable; every agent keystroke shown in the pane border and appended to an owner-only log |
| Policy file | agent edits its own grants | `policy.json` refused when not owned or group/world-writable; the agent API has no write path to it; absent policy = no agent input at all |
| Agent API | used by any local process | separate socket from the UI socket, same owner-only rules, plus a per-agent token from the policy file; no token = read nothing |

Out of scope here: SSH (v0.0.3), network listeners of any kind (none in v0.0.2), Claude Code hooks (v0.0.4).

## Children (proposed)

| Child | Scope | Depends on |
|---|---|---|
| **A — pane server and attach** | `t-rex serve` owns PTYs (spawn the user's `$SHELL`), owner-only socket, peer-uid check; UI attaches, detaches (`prefix d`), reattaches with shells alive; split horizontal/vertical, focus move, close pane; resize passes through (`TIOCSWINSZ`). No emulation polish, no agents. | v0.0.1 merged |
| **B — emulation, hostile-output containment, copy and paste** | VT parser per pane (crate pinned, see decision 2) rendered into Ratatui cells; scrollback cap; title and query replies dropped; OSC 52 read never honoured, OSC 52 write per the clipboard rule; selection confined to one pane (mouse drag and keyboard copy mode over the scrollback) copied to the local clipboard by OSC 52 to the outer terminal, or `pbcopy` / `wl-copy` / `xclip` when local; paste arrives as bracketed paste from the outer terminal and goes to the focused pane (wrapped in bracketed-paste markers only when the pane's app enabled them); OSC 7501 per pane lights the pane border and feeds the existing item view. Fuzz-style tests with recorded hostile byte streams. | A |
| **C — echo-off detection and masked dots** | **Proof first** (rule: prove external behaviour): `tcgetattr` on the PTY master reports the slave's `ECHO` flag while `sudo`/`ssh`/`read -s` prompt, on macOS 26 (m4) and Linux (Ubuntu, demo VM or ACG); capture host, date, versions. Then: per-pane echo state polled on input; masked dots while off (setting `mask_secret_input`, default on); nothing logged. | A |
| **D — agent input API and policy** | `policy.json` (per agent: token, panes it may read, panes it may type into, answerable prompt patterns); agent socket; read-screen and send-keys calls; refusal while echo off (from C) becomes a `blocked`/`auth` item; every agent keystroke shown and logged. No policy = feature off, tested. | B, C |

**Child Z — v0.0.1 review follow-ups** (Neon blind review of PR #1, 2026-12-11, verdict APPROVE WITH FIXES, no
blockers; enabling work of this plan, first to dispatch, small):
1. Test that a source writing escape sequences to stderr never reaches t-rex's stdout/stderr (`src/source.rs:51`
   `.stderr(Stdio::null())` has no guard; a mutant to `inherit()` passes today). Security: hostile source output.
2. `once_sanitizes_hostile_text` asserts exit 0 and that the sanitized text rendered (can false-pass today).
3. `app_keeps_last_good_items_on_error` seeds the other source and asserts its items, refresh time and error stay.
4. `protocol::parse` reads top-level `schema` before deserialising the v1 body, so a `t-rex/v2` document reports
   `UnsupportedSchema`, not `Parse`.
5. `print_snapshot` uses the same hint length cap as the view (300, `src/main.rs:292` vs `src/ui.rs:22`).
Nits to take along: CHANGELOG lists `cargo deny` and `--all-targets`; file identity rechecks compare `(dev, ino)`;
`init: cannot create <path>` wording; unused `path.is_some()`; `display_blocked` gets a caller or a test; duplicate
pane titles; `init` XDG test checks a clean dir and the `within(...)` prefix in tests 3-6.

A–C ship a useful tmux-like t-rex with no agents. D is the agent feature; if review finds it too big, D moves to
v0.0.3 and SSH to v0.0.4 (decision 4).

## Open decisions (operator)

1. **Prefix key — decided (operator, 2026-12-11):** t-rex runs directly in a terminal emulator (iTerm, Terminal,
   Windows Terminal, Linux terminals), not inside tmux, so "either Ctrl-A or Ctrl-B should be fine as long as we allow
   users to redefine that key". Default **Ctrl+B**, configurable; pressing it twice sends a literal Ctrl+B to the pane
   (for tmux on a host reached from a pane).
1b. **Copy and paste — decided (operator, 2026-12-11):** built into t-rex, because the outer terminal's selection
   spans pane borders and copy/paste across SSH is a standing problem (today worked around by `cp-srv.sh`, which serves
   the Mac clipboard on the remote's loopback through `ssh -R`, readable by any process on that host). See child B and
   the clipboard row of the threat model. In v0.0.3 SSH panes are drawn locally, so copying remote text and pasting into
   a remote pane need no tunnel; this is the replacement for `cp-srv.sh`.
1c. **Image paste — decided (operator, 2026-12-11: "the ctrl+v paste the image"):** apps such as Claude Code paste an
   image by reading the clipboard themselves when they receive Ctrl+V; no terminal can paste an image. v0.0.2: t-rex
   never binds Ctrl+V and passes it to the focused pane unchanged, so a local pane behaves as in the outer terminal.
   v0.0.3 (SSH panes): `prefix v` reads the image from the local clipboard, uploads it over the pane's own SSH
   connection to an owner-only remote directory (0700, files 0600, size-capped, removed after a retention window), then
   types the remote path into the pane. Only on that human keypress; never from pane output; never in agent panes.
2. **Terminal emulator crate.** `vt100` (small, simple grid, used by `tui-term`) vs `alacritty_terminal` (complete,
   heavier, tracks Alacritty releases). Recommendation: **`vt100` + `tui-term`**, pinned, with B's hostile-stream tests
   deciding; switch only if a test case cannot pass.
3. **Server lifetime.** Recommendation: `t-rex` starts the server on first attach and the server exits when its last
   pane closes (tmux behaviour); `t-rex serve` exists for scripts.
4. **D in v0.0.2 or v0.0.3.** Recommendation: keep D in v0.0.2 only if A–C land by the end of next week; otherwise
   cut v0.0.2 with A–C.
5. **Keystroke log location and retention.** Recommendation: `$XDG_STATE_HOME/t-rex/agent-input.log` (0600), one line
   per agent send (time, agent, pane, printable rendering of the keys), 30 days.

## Acceptance (sketch — each child spec carries the full YAML)

- must: with no agent and no policy configured, panes, split, detach/reattach and OSC 7501 all work.
- must_not: a socket or directory owned by another user or wider than owner-only is used (server refuses to start).
- must_not: a byte sequence from one pane changes the user's real terminal (title, clipboard, colours outside the
  pane) or reaches another pane.
- must_not: agent keystrokes reach a pane whose termios has `ECHO` off, or a pane the policy does not grant.
- must_not: a typed character is printed or logged while echo is off (dots only, count only).
- must_not: any pane obtains the clipboard's contents (OSC 52 query answered), or an agent pane writes the clipboard.
- must: a selection never includes text from another pane; paste reaches only the focused pane.
- must: Ctrl+V reaches the focused pane as the single byte 0x16 (image paste in a local Claude Code pane works as in the outer terminal); t-rex binds no non-prefix key.
- evidence (live, operator): split/detach/reattach on m4; `sudo -v` in a pane shows dots and blocks an agent.
