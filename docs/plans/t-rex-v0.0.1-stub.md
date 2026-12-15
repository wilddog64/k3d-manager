# t-rex v0.0.1 (stub) — live view of Claude and sub-agent work across projects

**Status:** STUB — not specced, not scheduled (operator, 2026-12-10)
**Origin:** `docs/ideas.md` row 2026-12-10 "Agentic inbox" (promoted to this OOB project)
**Repo:** `wilddog64/t-rex` (to create), **private** (operator, 2026-12-10: "start with private until all security and others are mature and ready to be public"); managed from k3d-manager with `bin/k3dm-codex-dispatch --project t-rex`, like tw-stock-demo; own release cycle, separate from k3d-manager

## Idea

A terminal view first (a tmux pane, also reachable through the web SSH console), a browser view later, both fed by one
collector. It shows a live tree: Claude at the root, then project, release and each agent run (Fable/Neon reviews, Luna
workers, Workflow runs, Slack `/ask` jobs) with state, elapsed time and what it waits on, plus a "waiting on you" lane
with one push per new item. Read-only first; talking to the CLI session comes later and reuses the web SSH console's
login. Details, sources and research in the ideas row.

## Positioning (Claude, 2026-12-10, from the READMEs of stablyai/orca and pingdotgg/t3code read that day)

Orca (MIT, ~172k stars: desktop and mobile "fleet of bots" app, any CLI agent, worktree or cloud VM per task, coordinator
agent, line-level diff notes, SSH hosts, "Remote Orca Server") and t3code (MIT, ~96k stars: "control plane for coding
agents", one server shared by desktop, web, phone and `t3` CLI clients, worktree per thread, one-button commit/push/PR,
T3 Connect relay, LAN or Tailscale) are mature agent workbenches. t-rex does not compete as a workbench. Its niche is a
view of the discipline k3d-manager already enforces: where each plan sits on the ladder (spec, intents, dispatch,
verified, landed, deployed, live-verified), what each agent is doing per project (OOB projects included), and what waits
on the operator, read-only first. Orca's README does not mention OSC 7501 (an earlier "reported implementer" note is
unconfirmed).

**Borrow these ideas**
- One server, many clients: TUI, browser and phone all show the same state (t3code).
- "Waiting on you" pings to the phone when an agent needs the operator (Orca mobile).
- Line-level notes on a diff sent back to the agent as focused feedback (Orca), later and opt-in.
- Scoped tokens per capability (t3code's `terminal:operate` style) if write actions ever arrive.
- Remote host pairing over Tailscale HTTPS rather than a vendor relay (t3code offers it as an option).

**Avoid these defaults**
- New sessions defaulting to full access (t3code's default for new threads): t-rex starts read-only, no write-back.
- Any device on the account connecting by default with new-device approval off (t3code): every new device approved.
- Pairing links that act as passwords: short-lived, single-use, never logged.
- A vendor relay carrying session data with no stated data handling.
- Review that is only a human reading a diff: show the evidence (pre-fix red, mutants, gate status) beside the diff.

## Questions to settle before the v0.0.1 spec

- Collector inputs: Claude Code hooks (SessionStart, SubagentStart/SubagentStop, Notification, PermissionRequest, Stop;
  HTTP hooks to a local daemon), dispatch run dirs and ledger, `bin/k3dm-waiting --json`, webhook job dirs.
- Wire format: OSC 7501 Program Status Protocol records (`id` paths, states, progress, base64 msg) rather than a new format.
- Language and TUI toolkit; where the collector runs (m4, m5 or both); how the TUI reaches it.
- Safety rules (ideas row item 5): reports are untrusted, control characters rejected, no write-back, source labelled,
  notifications rate-limited, secret filter at the collector, no action from a report.
- Language: Rust with Ratatui (Claude's recommendation 2026-12-10; operator to confirm): memory-safe parsing of untrusted
  reports, one binary per OS, herdr precedent, `osc7501-rs` crate; pinned `Cargo.lock`, `cargo test`, `clippy`, `cargo
  deny` as gates. Targets: macOS arm64 first (all three Macs), Linux next, Windows later (no tmux there).
- Builds (operator, 2026-12-10: "we can use vagrant/virtualbox to build the plaform specific binaries"): local builds,
  no CI minutes on a private repo. m4 has VirtualBox 7.2.22 and Vagrant 2.4.9 on arm64: VirtualBox on Apple Silicon runs
  arm64 guests only (Linux arm64, Windows 11 on Arm), not x86_64. So: macOS binary built natively on the Mac (macOS
  cannot run as a VirtualBox guest); Linux arm64 and Windows-on-Arm in Vagrant boxes; x86_64 Linux by cross-compiling
  (`cargo-zigbuild` or a musl target) or an OrbStack amd64 machine (Rosetta); x86_64 Windows by cross-compile or a later
  CI runner. Pin Vagrant box versions like images.
- x86_64 via an ACG sandbox (operator, 2026-12-10: "for windows part, might consider to sping one from ACG sandbox that
  probably can solve x86_64 issue"): an AWS EC2 x86_64 instance in the ACG sandbox can build Linux x86_64 and Windows
  x86_64 natively. Constraints: sandbox lifetime is hours, so the box is throwaway and rebuilt per release; provisioning
  is operator-run (`acg_provision` is gated), and its AWS credentials never pass through Claude; no GitHub credential on
  the VM (copy a source tarball in, copy the binary out); whether the sandbox allows Windows AMIs and their instance
  types is unverified (check before relying on it).
- Not as build hosts (Claude, 2026-12-10, operator asked about the Hostinger node and the friend's VM): Hostinger is
  internet-facing and the planned pentest/honeytoken target, so no private source, toolchain or repo key there; the
  friend's VM is a possible customer's locked-down demo host (TCP-only egress, AppArmor), so no unrelated private builds
  there. Either may later run a t-rex collector or serve as a smoke-test target, through its own spec (and the friend's
  agreement for his VM).
- Prerequisite in k3d-manager: stop `bin/k3dm-waiting` listing old review runs as "land or abandon".
