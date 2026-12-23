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
