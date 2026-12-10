# t-rex v0.0.1 — read-only live view of agent dispatches and the operator queue

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); redesign to an agent-agnostic interface pending (operator 2026-12-10); no intents
**Project:** `t-rex` (OOB, repo `wilddog64/t-rex`, **private** until security matures; operator 2026-12-10)
**Stub:** `docs/plans/t-rex-v0.0.1-stub.md` (positioning, build hosts, later releases)
**Decisions (operator, 2026-12-10):** scope "Yes, as proposed"; language "Rust + Ratatui"; toolchain "rustup, pinned"
**Risk:** low for child A (one new read-only output mode), medium for child B (new codebase that parses untrusted text)

## Design principle (operator, 2026-12-10)

"t-rex should provide an interface to allow integration with different agents and not tightly couple with
k3d-manager. Treat k3d-manager as its first contract client." t-rex owns a versioned source protocol (`t-rex/v1`:
sources are local programs configured by path and argv, each printing one JSON document of items with OSC 7501 states);
t-rex code never names k3d-manager. The k3d-manager mapping lives in a k3d-manager adapter. Children A and B are being
rewritten to this design (rev 2) after the Neon review of rev 1.

## Goal

One terminal pane on m4 that answers "what are the agents doing and what waits on me", across every project
k3d-manager dispatches for. v0.0.1 is read-only and local: it runs two existing read-only commands, parses their JSON,
and draws two panes. No daemon, no network, no hooks, no write actions.

## Children

| Child | Repo | What | Spec |
|---|---|---|---|
| A | k3d-manager | `bin/k3dm-codex-dispatch open --json`; `t-rex` row in `scripts/etc/projects.list` | `t-rex-v0.0.1-child-a-dispatch-open-json.md` |
| B | t-rex | Cargo scaffold, pinned toolchain, gates, CI; the `t-rex` TUI reading child A's JSON and `bin/k3dm-waiting --json` | `t-rex-v0.0.1-child-b-tui-scaffold.md` |

Order: A lands first (B's input contract). B dispatches with `--project t-rex` after A lands and the registry row is
on the branch dispatch reads.

## Done before this plan (2026-12-10)

The waiting queue listed 19 finished blind-review runs as "land or abandon" (started without `--role review`, so
`close` refused them). Claude abandoned them with a reason; `bin/k3dm-waiting --json` now shows only live items. Keeping
review dispatches on `--role review` keeps it that way.

## Later releases (not in scope)

Operator, 2026-12-10: "Might consider adding ssh and tmux like function in next two releases".
- v0.0.2 tmux-like panes (local): each pane a real PTY; split, focus, detach and reattach with sessions surviving the
  UI (owner-only socket); OSC 7501 parsed from each pane's output so agents that report status light up their pane.
  First interactive release: its spec carries a threat model (pane powers, session socket protection, hostile output
  contained in its pane).
- v0.0.3 SSH: remote panes through the system OpenSSH (existing keys, agent, known_hosts; strict host-key checking;
  no own SSH crypto); hosts from configuration, never hard-coded.
- v0.0.4 Claude Code hooks as live events and the shared collector (was v0.0.2/v0.0.3).
- v0.0.5 browser view (was v0.0.4).
Build hosts (Vagrant arm64, ACG CloudFormation x86_64) when a second OS is needed.
