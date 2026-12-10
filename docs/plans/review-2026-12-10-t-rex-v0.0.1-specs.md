# Blind review brief — t-rex v0.0.1 children A (k3d-manager) and B (t-rex)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "Can we get started with t-rex" with scope "Yes, as proposed", "Rust + Ratatui", "rustup, pinned" (blind review is the standard step before intents for a medium-risk spec)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/t-rex-v0.0.1-child-a-dispatch-open-json.md` (low risk) and `docs/plans/t-rex-v0.0.1-child-b-tui-scaffold.md`
(medium risk), parent `docs/plans/t-rex-v0.0.1-live-agent-view.md`. Child A adds `open --json` to
`bin/k3dm-codex-dispatch` and a `t-rex` row to `scripts/etc/projects.list`. Child B is a new Rust (Ratatui) TUI in a
separate private repo that runs two fixed local commands and draws their JSON; its worker cannot read the parent.

## Check especially

- Child A: exact key set and types vs the ledger events written at `bin/k3dm-codex-dispatch:1277-1279`; same filters as
  text mode (`_dispatch_open` ~1835-1880); exit codes (text mode exits 1 when rows print, `--json` must exit 0); every
  reader of `projects.list` (dispatch `:15,39`, `scripts/lib/waiting_queue.py:154-195,240-250`,
  `bin/k3dm-vectordb-metrics:1176-1245`) and what a private-repo row does on the hub; whether tests 1-6 can fail.
- Child B: can hostile text from a slug, action or branch still reach the terminal (sanitize covers C0, DEL, C1; what
  about other Unicode such as bidi overrides U+202E, zero-width chars, wide chars breaking layout)? Is the inline
  contract enough for a worker with no access to k3d-manager? Timeout/kill semantics on macOS for a child that forks;
  whether `k3dm-waiting --json` every 60 s (it calls `gh`) is acceptable; terminal restore on panic; CI matrix and
  action pins; deny.toml bans and license list; whether each `must_not` is red on its named mutant and tests that cannot
  fail (test 14's static scan, test 9's shell check).
- Anything missing from Files, Contract readers, Proof owed or What NOT to Do; whether E2 (operator live check) is
  sufficient.

## Output

Verdict per child: READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with the
file:line evidence you checked.

## Files

Read only: the three specs above, `bin/k3dm-codex-dispatch`, `scripts/etc/projects.list`,
`scripts/tests/bin/codex_dispatch_project.bats`, `scripts/lib/waiting_queue.py`, `bin/k3dm-waiting`,
`bin/k3dm-vectordb-metrics`, `docs/plans/t-rex-v0.0.1-stub.md`.
