# t-rex v0.0.3: the flow view — what agents and the operator are doing, read-only (stub)

**Status:** STUB — 2026-12-21 (Claude): direction set by the operator; no design, not reviewed, no Acceptance, not to be dispatched
**Operator, 2026-12-21:** "we should come back to focus ai command center idea but allow some light way tmux function, those basic keyboard movement. the main idea should focus on how t-rex can present the command flow between agents and I. we need some terminal function but should not be too complicate as you can execute most of the commands except some sudo commands. what do you think?" — then "yes" to this order: v0.0.2 finish (A2c, A2d, current folder); v0.0.3 this flow view, read-only; v0.0.4 answer approvals in t-rex and the one-time window for sudo and passwords (child C).
**Two parts (operator, 2026-12-22):** "maybe t-rex agent for agent workflow and t-rex attach for tmux like way", then "yes" to this split and order. One program, two commands, shared security code:
- `t-rex agent`: this plan (v0.0.3, read only), then approvals and the one-time window (v0.0.4). The one-time window uses the pane code of `t-rex attach`.
- `t-rex attach`: v0.0.2 as planned, with zoom, scroll back and copy mode (operator, 2026-12-22 and 2026-12-23: before this plan); v0.0.5 adds windows (from `t-rex-v0.0.3-leave-tmux.md`). Rule: `attach` gets a function only if the operator uses it in tmux each week.
- Decided (operator, 2026-12-22): "we just do what you recommend two modes in one program". The two modes share only common modules (security, panes, settings); neither uses the internal code of the other, so a later change to two programs stays cheap.
- Open: what plain `t-rex` opens (today: the list view); decide in the v0.0.3 spec.
**Reference page:** "T-Rex Command Center" mock-up (operator's artifact AygQuw9dZUfmuDksYwN918, sample content): repos, topics, agent status, events line, approval cards, one-time window.
**Repo:** `wilddog64/t-rex` (private)

## What it shows (first slice, read-only)

- **Needs you:** approvals, live checks, one-time commands, each with its context.
- **Running:** each agent (Claude, Luna, Neon, CI): what it works on, since when, the last message between agents.
- **Events line:** landed, failed, review back, CI red; newest first.

## Open, technical (Claude, before the spec)

- Sources, read only: dispatch run dirs (`~/.local/share/k3d-manager/worktrees/*/*.run`: agent, model, exit, log), `bin/k3dm-codex-dispatch status`, spec and bug Status / Waiting-on lines, CI through `gh`; through the versioned source interface (`sources.json`, `docs/source-protocol.md`), so k3d-manager stays a client, not a dependency.
- Agent text shown in t-rex is untrusted (sanitize, width clip; B1 rules).
- How "needs you" is known without a new queue: from the Waiting-on lines and open cards, or a small file the coordinator writes.

## Not in this slice

- Answering anything from t-rex (v0.0.4); the one-time window (v0.0.4, after child C).

## Agent communication (operator, 2026-12-23)

Operator, after a day with two Claude sessions side by side: "we do need to make t-retx to support agent commucation. I expect we will have more like
this happen later on". Earlier the same day: "but I like to know what you guys are talking about. so t-rex agent one might work".

What happened that day, as input for the spec:

| Seen | What `t-rex agent` needs |
|---|---|
| The operator carried each message between two sessions by hand | sessions post to one local board; t-rex shows it live |
| One session wrote its notes into the other's public repo, and they were published | show who holds which repo, and warn when a session changes files in a repo that another session claims |
| One session must not read some text of the other | a session reads fixed fields only; sentences go to a separate file that only the operator's t-rex reads |
| A claim was signed with the other session's name | t-rex sets the sender from the pane, the session does not choose it |
| No session wakes up when a line is posted | show "not seen yet" for each line, and wake the session (see below) |

- **Exists today:** a local board with a writer and a reader, `~/.local/share/agent-board/` (JSON lines, fixed fields, checked on both sides). It is the first source.
- **Rules that stay:** a line gives information. It never approves anything and never starts a command. All text shown is untrusted and cleaned.
- **First slice proposed (Claude):** a source program that prints the board as `t-rex/v1` items, so today's `t-rex` list view shows it without a change in t-rex.
- **Wake a session (operator, 2026-12-23):** "is it poosble both you and opus 4.8 be aware of message arrive and need your attenstion? we probably also need this build into t-rex". Works today without t-rex: `board-wait --for <name>` ends when a
  message for that session is new or changed, prints only its checked file name, and the end of a background command wakes a Claude Code session. Limits: each session must start it again after each message, and it stops with the session.
  In t-rex: mark the pane that has an unread message, show the message to the operator, count the unread ones in the status row. t-rex sends the name only, never the text, and stops when two sessions wake each other again and again.
- **Open for the operator:** the place of this plan in the order (after the v0.0.2 release; it takes over A2d from `t-rex-v0.0.2-panes.md`: the items view by `prefix i`, operator, 2026-12-25); if t-rex may type into a session's pane to wake it.
