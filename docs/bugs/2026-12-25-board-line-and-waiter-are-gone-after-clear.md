# Bug: after /clear or a restart, the board line and the board listener are gone without a word

**Status:** OPEN — captured 2026-12-25, not specified
**Priority:** P2 (proposed; a message to another session was not received for three hours, the way around is by hand)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Inter-agent messages go silently unreceived for hours after /clear or restart; workaround is restarting board-wait manually."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** pre-existing (the line above the prompt is from 2026-12-23)
**Should have been caught by:** live check
**Introducing change reviewed:** no
**Waiting on:** spec — since 2026-12-27
**Prior art:** `docs/bugs/2026-12-25-clear-hook-loads-the-same-handoff-for-every-agent.md` — same moment, other topic (which handoff is loaded); exact-slug search of `docs/bugs/` and `docs/issues/`; similarity search not available on the m4 (login keychain locked over ssh)

## Problem

Operator, 2026-12-25: "I didn't see your mod is on, and did you start the message board then drop message?"

1. `/clear` gives the session a new number. `~/.local/share/agent-board/board-wait` writes number and name into `claude-session-names.json` only when it starts. The waiter of before goes on, so nothing writes the new number, and the line above the prompt (`agent-board-line`) stays empty.
2. The waiter ends after each message and at each restart of a session. If the session does not start it again, nobody listens. The other side sees nothing of this: a message of 16:03 was still not received at 18:55.

## Way around

Stop the waiter and start it again in the background: `~/.local/share/agent-board/board-wait --for NAME`.

## Ideas for the fix

- The hook of the session start (`.claude/hooks/handoff-on-clear.sh`) writes the new number under the name in `K3DM_AGENT`, and its text tells the session to start its waiter if none runs.
- `board-write` says when the other side has no waiter.
- The line shows "nobody listens" when no waiter runs for this name.
