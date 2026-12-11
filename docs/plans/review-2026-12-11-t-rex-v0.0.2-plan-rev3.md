# Review brief — t-rex v0.0.2 plan rev 3 (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the plan on its own and against the t-rex code, not against
any earlier review's verdict
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md)
**Intent approved:** operator, 2026-12-11
Approval given in session ("yes").

**Intent:** An independent reviewer confirms the v0.0.2 plan closes every security gap found in review, and that each
child is small enough for one worker run.

## Task

Review `docs/plans/t-rex-v0.0.2-panes.md` (rev 3a) read-only. The code it builds on is t-rex branch `v0.0.2` at
`d6ebfd6` (`gh api repos/wilddog64/t-rex/contents/<path>?ref=v0.0.2`, or `git -C ~/src/gitrepo/personal/t-rex show
v0.0.2:<path>`). Report BLOCKING / SHOULD / NIT findings, each with the plan section (or code file:line), and a
verdict: READY FOR CHILD SPECS / READY WITH FIXES / NOT READY.

Check:
- **Threat model:** every power a pane, a local user or a hostile program gains is a row with a testable control; no
  row relies on a text filter where a real boundary is needed; nothing an agent could use ships in v0.0.2.
- **Terminal states:** the cooked / secret / raw rule is correct for shells, editors and password prompts; the known
  gaps (raw-mode password prompts, `sudo` inside `ssh`) are stated and do not break a v0.0.2 must.
- **Sockets:** both server and client check the runtime directory and the peer; the stale-socket and `sun_path`
  handling is sound on macOS and Linux.
- **Containment:** the query-reply allowlist answers nothing attacker-chosen; OSC 52 read is never honoured and write is
  off by default; paste cannot end the bracket early; cell text cannot paint outside its pane.
- **Gates changed:** the narrowed `tests/static_scan.rs` and `deny.toml` rules keep `#![forbid(unsafe_code)]` and the
  existing bans everywhere they are not needed; the crate proofs listed are enough to dispatch A1.
- **Windows image paste (decision 1c):** `image_paste_key` (Ctrl+Shift+V under Windows Terminal through WSL, sending
  byte 0x16 to the pane) is feasible; the listed proofs (modifier reporting, Windows Terminal's own binding, clipboard
  image reachable from WSL) are the right ones; the fallback works.
- **Children:** A1, A2, B1, B2, C are each small enough for one worker run, have disjoint files where they may run
  together, and their order is right; anything missing from all of them.
- **Acceptance sketch:** every must_not can be made red by removing a named control (mutant), each "no effect" check has
  a positive control, live evidence covers the platforms the plan claims (macOS iTerm2 and Terminal.app, Linux).
- **Rules:** t-rex code never names k3d-manager, an agent product or a host; t-rex works fully with no agent and no
  settings file; plain `t-rex` stays the v0.0.1 viewer.

## Files

| File | Use |
|---|---|
| `docs/plans/t-rex-v0.0.2-panes.md` | the plan under review |
| `docs/plans/t-rex-v0.0.1-live-agent-view.md` | design rules and the later-releases section it came from |
| t-rex `v0.0.2`: `src/*.rs`, `tests/static_scan.rs`, `deny.toml`, `.github/workflows/ci.yml` | the code and gates it changes |

## What NOT to Do

- Do NOT edit, commit or push anything in any repo; do NOT post on GitHub.
- Do NOT run t-rex, cargo builds or any network probe; reading is enough.
