# Blind review brief — t-rex v0.0.1 child D (`t-rex init`, zero sources valid, 30 s / 60 s defaults)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only (spec here); t-rex read only at `~/src/gitrepo/personal/t-rex` (branch `v0.0.1`, `b92ed096`)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "can you spec out t-rex init plan and have fable/neon reviewed then send me intents"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/t-rex-v0.0.1-child-d-config-init.md`, checked against t-rex `src/main.rs`, `src/config.rs`,
`src/source.rs`, `src/ui.rs`, `tests/once.rs`, `tests/static_scan.rs`, `README.md`.

## Check especially

- File-system safety of `t-rex init`: `create_new` and symlinks (final component and parent), races between the
  directory check and file creation, `DirBuilder` mode with `recursive(true)` (does it apply 0700 to every created
  ancestor, and what umask does to it), refusing rather than chmod-ing existing directories, cleanup on a failed write.
- Whether the "current behaviour" claims match the code at the stated lines.
- The exit-code change (no sources: `--once` exit 0) and every existing test or doc that pins the old behaviour or the
  old hint text or defaults.
- Whether each `must_not` is red on its named mutant and tests 1-8 can fail; anything that would pass on macOS but
  fail on Linux CI (modes, `HOME` handling, env removal).
- Gaps in Files, Proof owed, What NOT to Do; anything Luna cannot do from the spec alone.

## Output

Verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with file:line evidence.

## Files

Read only: the spec; t-rex `src/`, `tests/`, `README.md`, `Cargo.toml`, `.github/workflows/ci.yml`.
