# t-rex v0.0.1 — read-only live view of agent dispatches and the operator queue

**Status:** LANDED — released: PR wilddog64/t-rex#1 merged 2026-12-11 (`72edd30`); Neon release review APPROVE WITH FIXES, no blockers, follow-ups in t-rex-v0.0.2-panes.md child Z
**Project:** `t-rex` (OOB, repo `wilddog64/t-rex`, **private** until security matures; operator 2026-12-10)
**Stub:** `docs/plans/t-rex-v0.0.1-stub.md` (positioning, build hosts, later releases)
**Decisions (operator, 2026-12-10):** scope "Yes, as proposed"; language "Rust + Ratatui"; toolchain "rustup, pinned"
**Risk:** low for child A (one new read-only output mode), medium for child B (new codebase that parses untrusted text)

## Design principle (operator, 2026-12-10)

"t-rex should provide an interface to allow integration with different agents and not tightly couple with
k3d-manager. Treat k3d-manager as its first contract client." t-rex owns a versioned source protocol (`t-rex/v1`:
sources are local programs configured by path and argv, each printing one JSON document of items with OSC 7501 states);
t-rex code never names k3d-manager. The k3d-manager mapping lives in a k3d-manager adapter. Children A and B are written to this design
(rev 2).

## Goal

One terminal pane that answers "what are the agents doing and what waits on me", for any agent or orchestrator that
can print a `t-rex/v1` document. v0.0.1 is read-only and local: t-rex runs configured source programs, parses their
documents and draws two panes. No daemon, no network, no hooks, no write actions. k3d-manager is the first source.

## Children

| Child | Repo | What | Spec |
|---|---|---|---|
| A | k3d-manager | First source: `open --json`, adapter `bin/k3dm-trex-source` (emits t-rex/v1), per-repo PR guard in the waiting queue, `t-rex` registry row | `t-rex-v0.0.1-child-a-dispatch-open-json.md` |
| B | t-rex | Protocol doc `t-rex/v1`, configured sources, Rust scaffold, gates, CI, the read-only TUI | `t-rex-v0.0.1-child-b-tui-scaffold.md` |
| C | lib-foundation | Pinned, checksum-verified `_install_rustup` and `_install_cargo_deny` (operator: installs via lib-foundation helpers) | `t-rex-v0.0.1-child-c-lib-foundation-install-rust-tools.md` |

Order: A and C first, in parallel. A gives the registry row and the first source; C, then a subtree pull and the
operator's one-time install on m4, gives B its toolchain proof. B dispatches with `--project t-rex` after both.

## Done before this plan (2026-12-10)

The waiting queue listed 19 finished blind-review runs as "land or abandon" (started without `--role review`, so
`close` refused them). Claude abandoned them with a reason; `bin/k3dm-waiting --json` now shows only live items. Keeping
review dispatches on `--role review` keeps it that way.

## Child D — config setup and defaults (operator, 2026-12-10)

Operator: "we should have a sensible configuration with t-rex an handle config directory creation". Decisions (answers
to Claude's two questions, 2026-12-10):
- Explicit `t-rex init`: creates the config folder (mode 0700) and a starter `sources.json` (mode 0600) with no
  sources; refuses to overwrite an existing file or follow a symlink; prints the path and the next step. Plain `t-rex`
  still never writes anything. A config with zero sources becomes valid (empty view with the how-to line).
- Source defaults change to a 30 s refresh and a 60 s timeout (from 10 s / 30 s), so slower sources such as the
  k3d-manager adapter need no per-source tuning.
Spec: `docs/plans/t-rex-v0.0.1-child-d-config-init.md` (to write). Child of this plan, no release slot.

## Later releases (not in scope)

Operator, 2026-12-10: "Might consider adding ssh and tmux like function in next two releases".
- v0.0.2 tmux-like panes (local): each pane a real PTY; split, focus, detach and reattach with sessions surviving the
  UI (owner-only socket); OSC 7501 parsed from each pane's output so agents that report status light up their pane.
  First interactive release: its spec carries a threat model (pane powers, session socket protection, hostile output
  contained in its pane).
- Agent ↔ TTY interaction, v0.0.2 (operator, 2026-12-10: "so our t-rex should be able to allow agent interact with tty
  session", after a `!` runner with no TTY could not answer a script's confirmation prompt): an agent may read a pane's
  screen and send keystrokes to answer a prompt it can see (`Type the disk name (disk4)`, `y/N`) only where policy grants
  "type into pane X"; t-rex shows and records the keystrokes. Password prompts are human-only: while the pane's
  terminal has echo off (`tcgetattr`, `ECHO` cleared, as `sudo`/`ssh` do) agent input is refused at the PTY and the pane
  becomes a `blocked`/`auth` item for the operator; the signal comes from terminal state, never from prompt text.
  Destructive confirmations are operator-only unless policy marks a prompt pattern agent-answerable. While echo is off,
  t-rex draws one masked dot per keystroke (operator, 2026-12-10: "can use show ***** for password? ... instead of blank
  and no visual clue"); it never records or shows the characters, shows length only, and a setting turns it off.
- v0.0.3 SSH: remote panes through the system OpenSSH (existing keys, agent, known_hosts; strict host-key checking;
  no own SSH crypto); hosts from configuration, never hard-coded.
  First child: random-input tests for the code that reads outside data (2026-12-19). Plan:
  `docs/plans/t-rex-v0.0.3-random-input-tests.md`.
- Agent tool policy, both releases (operator, 2026-12-10: "As this involving LLMs so ssh function should be tight and
  secure ... might consider default tools that agent can use or allow users to configure what tool agent can use"):
  default-deny tool set for agent panes; user-configured allowlist (`policy.json`, per agent or pane: tools, read/write
  paths, hosts, SSH yes/no), refused when writable by others, never editable by an agent; SSH human-only by default,
  agent SSH only to policy-named hosts with allowlisted commands, no agent forwarding or ssh-agent/key access from agent
  panes, strict host keys, every agent session recorded; enforcement at real boundaries (OS sandbox locally, forced
  commands and a restricted account remotely; t-rex text checks are a first filter only, the /ask lesson); anything
  outside policy becomes a `blocked`/`permission` item that waits for the operator. Each release spec carries a threat
  model and a mutant per boundary.
- No agent required, every release (operator, 2026-12-10: "one thing I forget about t-rex is that it should also
  work if agent is not configured"): t-rex is fully usable with no agent configured. The viewer, panes and SSH work
  on their own; agent features (agent panes, tool policy, hooks) are opt-in, and a missing or broken agent setup never
  stops t-rex from starting or blanks other panes. Each release spec carries a test that runs with no agent configured.
  v0.0.1 already meets it: it knows no agent, every item field naming one (`agent`) is optional, and with no sources it
  starts and says how to add one. Child D makes that state a success: `--once` exits 0 with a hint line (it
  exited 1 before), so a script reads the hint, not the exit code, to tell "no sources".
- v0.0.4 read-only multi-repo git source: every repo the AI workflow manages, its branches, worktrees, dirty state,
  ahead/behind and head CI as `t-rex/v1` items (operator, 2026-12-11: "t-rex v0.0.4 should build git integration";
  end goal "one view for all the projects manage by current AI workflow"). Plan: `docs/plans/t-rex-v0.0.4-git-source.md`.
- v0.0.5 Claude Code hooks as live events and the shared collector (was v0.0.4).
- v0.0.6 browser view (was v0.0.5).
Build hosts (Vagrant arm64, ACG CloudFormation x86_64) when a second OS is needed.
