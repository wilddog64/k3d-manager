# Review brief — t-rex v0.0.1 release PR (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the diff against the specs, not against any verdict
**Parent:** [`t-rex-v0.0.1-live-agent-view.md`](t-rex-v0.0.1-live-agent-view.md)
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved").

## Task

Review `wilddog64/t-rex#1` (`v0.0.1` into `main`) read-only (`gh pr diff 1 -R wilddog64/t-rex`, `gh pr view`,
`gh api repos/wilddog64/t-rex/contents/<path>?ref=v0.0.1`); do not comment on GitHub, do not check out, do not push.
Report BLOCKING / SHOULD / NIT findings with file:line and a verdict (APPROVE / APPROVE WITH FIXES / REQUEST CHANGES).

Check:
- Every Change in child B and child D is present, and nothing outside them except `CHANGELOG.md` and the README
  status line.
- The code never names k3d-manager, an agent product or a host: t-rex owns the `t-rex/v1` interface and
  k3d-manager is only a client (parent, Design principle).
- t-rex starts and is fully usable with no agent and no sources configured (`--once` exits 0 with the hint line).
- Source handling is safe against a hostile or broken source: absolute `argv` only, no shell, timeouts enforced and
  the child process group killed, stdout size capped, stderr never shown, terminal control characters in source text
  never reach the terminal.
- Config safety: the file and directory must belong to the user and must not be group- or world-writable; `init`
  never overwrites, never follows a link, creates 0700/0600.
- Tests would fail if each of those guards were removed; CI runs fmt, clippy `-D warnings` and `cargo test --locked`
  on the pinned toolchain; `Cargo.lock` is committed and `deny.toml` is in force.
- `CHANGELOG.md` matches what the code does.

## Files

| File | Use |
|---|---|
| `docs/plans/t-rex-v0.0.1-live-agent-view.md` | parent: design principle, scope |
| `docs/plans/t-rex-v0.0.1-child-b-tui-scaffold.md` | spec for the protocol and view |
| `docs/plans/t-rex-v0.0.1-child-d-config-init.md` | spec for `init`, zero sources, defaults |

## What NOT to Do

- Do NOT post reviews or comments on GitHub; do NOT edit, commit or push anything in any repo.
