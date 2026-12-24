# t-rex v0.0.6 (stub) — clipboard over ssh, so the `com.clip.*` servers can go

**Status:** STUB — 2026-12-22 (Claude): not specced; release v0.0.6 proposed by Claude, because v0.0.5 already holds windows, scroll back, zoom, the usage source and the Duet bridge
**Operator, 2026-12-22:** "if we can get t-rex to provide those functionality then we can retire them"
**Operator, 2026-12-22, later:** "mouse will work: [...] but I like copy mode complete before we turn those services off". So all four servers stay until copy mode (B2) is complete.
**Repo:** `wilddog64/t-rex` (private)
**Part of:** `t-rex attach`

## What runs today

Four start entries on the Mac that the operator sits at. Each one is a `socat` listener on `127.0.0.1` with no password.
`RemoteForward` lines in `zshdotfiles/ssh/*/config` give the other Mac (m2, m4, m5) the same access during an ssh session.

| Start entry | Port here, port on the other Mac | Moves | Who uses it (read-only search on the m4, 2026-12-22) |
|---|---|---|---|
| `com.clip.serve-copy` | 7366, 17366 | text from the other Mac to this clipboard | `~/.local/bin/clip-copy`, called by `y` in tmux copy mode |
| `com.clip.serve-paste` | 7365, 17365 | clipboard text of this Mac to the other Mac | `~/.local/bin/clip-paste`; no key, script or shell history line on the m4 calls it. `put` on a Mac calls `pbpaste` |
| `com.clip.serve-img-paste` | 7367, 17367 | clipboard image of this Mac to the other Mac | `clip-img get` |
| `com.clip.serve-img-copy` | 7368, 17368 | image from the other Mac to this clipboard | `clip-img send` |

The weakness: any program on the other Mac can read this clipboard during the session, with no key press and no notice.

## Decisions that already exist (`t-rex-v0.0.2-panes.md`, operator, 2026-12-11)

- 1b: copy and paste are built in; ssh panes are drawn on the local Mac and replace `cp-srv.sh`.
- 1c: in ssh panes, `prefix v` uploads the clipboard image over the ssh connection of the pane to a folder that only the
  owner can read, and types the path. Only a key press by a person starts it. It never works in agent panes.
- 1d: a pane never reads the clipboard. A pane writes to it only when a setting for that host turns it on (OSC 52).

These decisions were placed in v0.0.3. The change of scope on 2026-12-21 moved v0.0.3 to the flow view, so ssh panes have
no release now. This stub gives them one.

## How t-rex replaces each server

| Today | In t-rex |
|---|---|
| `serve-copy` | copy mode in an ssh pane writes to the local clipboard, because the pane is drawn here |
| `serve-paste` | normal paste of the terminal; t-rex sends it to the pane |
| `serve-img-paste` | `prefix v` (1c) |
| `serve-img-copy` | **not covered by a decision**; see the open question |

No part of t-rex listens on a network port for this.

## Needs first

- ssh panes: the t-rex client on this Mac owns the ssh connection. `t-rex attach` started inside an ssh session on the
  other Mac cannot see this clipboard.
- Copy mode (B2), placed in v0.0.2 with scroll back (operator, 2026-12-23; before that v0.0.5).

## Seen live (operator, 2026-12-22)

t-rex on the m4, opened from the m2 over ssh, one pane with ssh back to the m2: mouse selection, Cmd+C and Cmd+V move one
line between the panes. The terminal does this; no `com.clip` server takes part. The paste guard (A2c) does not exist yet, so a paste
of several lines can run them.

## Open questions for the operator (before the spec)

1. Image from the other Mac to this clipboard (`clip-img send`): is it still needed?
2. `prefix v` never works in agent panes (1c). Is the main use of `clip-img get` to show a screenshot to Claude on the
   other Mac? If yes, 1c needs a new decision.

## When it is done

Remove, on each Mac: the four start entries, the `RemoteForward` lines for 17365 to 17368, `clip-img`, `cp-srv.sh`,
`revsrv.sh`, `com.clip.bridge.plist`, and the rows in `approved-programs.toml` of adversary-checks. Change `clip-copy` to
`pbcopy` only and `clip-paste` to `pbpaste` only. The two text entries are on the m4 but not in `zshdotfiles`.
