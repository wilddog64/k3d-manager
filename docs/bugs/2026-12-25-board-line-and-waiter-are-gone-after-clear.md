# Bug: after /clear or a restart, the board line and the board listener are gone without a word

**Status:** LANDED — `8b786f1d` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; Claude repaired three gaps; BW-E1: 22 tests, 7 of 7 planted errors caught; the two instruction files approved by the operator)
**Fix commit:** 8b786f1d
**Priority:** P2 (proposed; a message to another session was not received for three hours, the way around is by hand)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Inter-agent messages go silently unreceived for hours after /clear or restart; workaround is restarting board-wait manually."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** pre-existing (the line above the prompt is from 2026-12-23)
**Should have been caught by:** live check
**Introducing change reviewed:** no
**Waiting on:** live check — since 2026-12-29 (BW-E2: only the restart half)
**Live check so far:** 2026-12-31, m4, after `/clear`: the handoff was loaded, the new session number stands in the names file as `k3dm`, and the waiter from before runs below the same `claude` process, so the hook gave no text. The same day a message of the other session arrived in this session by itself, through that waiter. Not seen yet: a restart.
**Intent approved:** standing approval, 2026-12-29
**Intent approval words:** all four points hold: one commit undoes it; no live system, a hook of this repository; no new choice about access, secrets, money or data loss; it repairs this recorded bug
**Prior art:** `docs/bugs/2026-12-25-clear-hook-loads-the-same-handoff-for-every-agent.md` — same moment, other topic (which handoff is loaded); exact-slug search of `docs/bugs/` and `docs/issues/`; similarity search not available on the m4 (login keychain locked over ssh)

## Problem

Operator, 2026-12-25: "I didn't see your mod is on, and did you start the message board then drop message?"

1. `/clear` gives the session a new number. `~/.local/share/agent-board/board-wait` writes number and name into `claude-session-names.json` only when it starts. The waiter of before goes on, so nothing writes the new number, and the line above the prompt (`agent-board-line`) stays empty.
2. The waiter ends after each message and at each restart of a session. If the session does not start it again, nobody listens. The other side sees nothing of this: a message of 16:03 was still not received at 18:55.

## Way around

Stop the waiter and start it again in the background: `~/.local/share/agent-board/board-wait --for NAME`.

## Facts (2026-12-29, m4, read-only)

- A background program outlives `/clear`, and its end is reported to the new conversation: in the saved sessions, 10 sessions that began with `/clear` got the result of a program that an earlier one had started.
  So a waiter that runs is good, also after `/clear`. What is missing is the new session number, and a waiter when none runs.
- It happened again on 2026-12-29: the waiter of the other session did not run after a restart, and three messages stayed unread until the operator asked.
- The hook gets JSON on its standard input with `session_id` and `source` (`startup`, `resume`, `clear`, `compact`).
- The names file is `~/.local/share/k3d-manager/claude-session-names.json`: written by `board-wait`, read by `bin/k3dm-dispatch-metrics`.

## Change

1. New `.claude/hooks/board-session.sh`, in `.claude/settings.json` under `SessionStart` without a matcher, so for each kind of start.
   - The name is `K3DM_AGENT`, else `k3dm`. Only `k3dm` and `seccheck`; any other name, or no program `~/.local/share/agent-board/board-wait`: it ends quietly with 0.
   - It writes `session_id` (only the form of a UUID) with the name into the names file, in the same way as `board-wait`: read, add, keep the newest 200, temporary file, rename. A damaged file starts new.
   - It looks for a waiter of this name that hangs below the same `claude` process as the hook (the chain of parents, by `ps -axo pid=,ppid=,command=`). A waiter of another session, or one whose session has ended, does not count: its message reaches nobody here.
   - None: it gives the session the text `No board watcher runs for NAME in this session. Start it once, in the background: ~/.local/share/agent-board/board-wait --for NAME. Start it again after each message.` One runs: no text.
   - It starts nothing and ends nothing itself. A failure of any part never stops the start of a session: exit 0, within 5 seconds.
2. Not here: `board-write` could say that nobody listens on the other side. That program is not in this repository and belongs to both sessions; it goes to the other session as a proposal on the board.

## Files

| File | Change |
|---|---|
| `.claude/hooks/board-session.sh` | new |
| `.claude/settings.json` | one entry |
| `scripts/tests/bin/test_board_session_hook.py` | new |

The changelog line is written by Claude at the landing, so that builds can run side by side.

## Contract readers

- `claude-session-names.json`: writers `board-wait` and now this hook; readers `bin/k3dm-dispatch-metrics`, the line above the prompt. The form stays: number to name.

## Tests

Scratch HOME, asserted first; stand-in for `ps` from a real capture with invented numbers.

1. `clear` with a new number: the number is in the file, the old ones stay. 2. No waiter: the text with the right name. 3. A waiter below the same `claude`: no text (control). 4. A waiter below another `claude`, one with parent 1, one for the other name, a shell line that only contains the words: the text comes. 5. `K3DM_AGENT=seccheck`: its name; `K3DM_AGENT=x`: nothing, nothing written. 6. Broken JSON, a number that is no UUID, a damaged names file, a read-only folder, `ps` that fails: exit 0. 7. 200 numbers are there: 200 stay, the newest is among them. 8. `settings.json` names the hook for each start.

## Acceptance

```yaml
must:
  - after each start and each /clear the session has its name in the names file
  - a session without its own waiter is told to start one
must_not:
  - a waiter of another session counts as the own one
  - the hook stops the start of a session, or starts or ends a program
evidence:
  - id: BW-E1
    kind: offline
    proves: all must and must_not, by tests 1 to 8
    intent: After a /clear or a restart, each of the two sessions knows by itself that it must listen to the board.
  - id: BW-E2
    kind: live
    proves: both must, at the next /clear and the next restart on the m4
    intent: You press /clear, and messages between the two sessions still arrive without your help.
interface:
  - .claude/hooks/board-session.sh
```
