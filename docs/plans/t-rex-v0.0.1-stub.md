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
- Not as build hosts (Claude, 2026-12-10, operator asked about the Hostinger node and the friend's VM): Hostinger is
  internet-facing and the planned pentest/honeytoken target, so no private source, toolchain or repo key there; the
  friend's VM is a possible customer's locked-down demo host (TCP-only egress, AppArmor), so no unrelated private builds
  there. Either may later run a t-rex collector or serve as a smoke-test target, through its own spec (and the friend's
  agreement for his VM).
- Prerequisite in k3d-manager: stop `bin/k3dm-waiting` listing old review runs as "land or abandon".
