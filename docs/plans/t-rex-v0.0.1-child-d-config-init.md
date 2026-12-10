# t-rex v0.0.1 child D — `t-rex init`, zero sources valid, works with no agent, 30 s / 60 s defaults

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); no intents
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (the worker cannot read it: everything needed is inline)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.1` at `b92ed096` (child B landed, CI green)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.1 --network` (cargo needs crates.io)
**Risk:** low (adds one command that creates a folder and a file in the user's own config directory; no new dependency)

Operator, 2026-12-10: "we should have a sensible configuration with t-rex an handle config directory creation";
answers to Claude's questions: "Explicit `t-rex init` (Recommended)" and "30 s refresh, 60 s timeout (Recommended)";
and "one thing I forget about t-rex is that it should also work if agent is not configured".

## Before You Start

Read `README.md`, `src/main.rs` (`args` :27-39, the `load` result handling :59-80, `once_run` exit :120-122),
`src/config.rs` (defaults `interval`/`timeout` :23-28, `validate` :32-35, `load` :59-118), `src/source.rs`
(`check_perms` :119-125, `current_uid`), `src/ui.rs` (empty-sources status line :19-23), `tests/once.rs`
(`once_survives_failed_sources` no-config case :140-153, `config_cli_reports_unsafe_and_missing_files` :180-208),
`tests/static_scan.rs`. Run cargo with `CARGO_HOME="$TMPDIR/cargo"` and
`PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"`; toolchain 1.100.1 and `cargo-deny` are installed.

## What t-rex does today (read from `b92ed096`)

- Config path: `--config PATH`, else `$XDG_CONFIG_HOME/t-rex/sources.json` (non-empty XDG), else
  `$HOME/.config/t-rex/sources.json`. A missing default file is `Ok(None)`; a missing `--config` file is
  `config: not found` (exit 2). Unsafe file or directory (another owner, group/world-writable, symlink): `config:
  unsafe permissions` (exit 2).
- `validate` rejects 0 sources (`1..=16`). Defaults: `interval_secs` 10, `timeout_secs` 30.
- No config: `--once` prints the empty snapshot plus `No sources configured. Add sources in
  $HOME/.config/t-rex/sources.json.` and **exits 1**; the TUI starts empty with that line in its status bar. The text
  names `$HOME/...` literally even when XDG is used.
- `once_run` exits 1 when there are no sources or all sources failed.

## Change

### 1. `t-rex init [--config PATH]`

- `args` accepts `init` only as the first argument, optionally followed by `--config PATH` once; anything else after
  `init` (including `--once`) is a usage error. Usage line becomes
  `usage: t-rex [--config PATH] [--once] | t-rex init [--config PATH]` (exit 2).
- Path resolution is the same as `load` (move it into one `pub fn config_path(explicit: Option<&Path>) ->
  Option<PathBuf>` in `config.rs` used by both). No resolvable path (no `HOME`, no XDG, no `--config`): stderr
  `init: cannot find a config directory (set HOME or use --config)`, exit 2.
- Directory: if the parent directory is missing, create it and any missing ancestors with mode 0700
  (`std::fs::DirBuilder` with `recursive(true)` and `std::os::unix::fs::DirBuilderExt::mode(0o700)`). Then check the
  parent with `symlink_metadata` exactly as `load` does: a symlink, another owner, or group/world-writable is refused
  with `init: unsafe permissions: <dir>` (exit 2). An existing directory is never chmod-ed.
- File: create with `OpenOptions::new().write(true).create_new(true)` and `OpenOptionsExt::mode(0o600)`.
  `create_new` fails on any existing path, including a symlink or dangling symlink, so nothing is ever overwritten or
  followed. On `AlreadyExists`: stderr `init: <path> already exists; not changed`, exit 1. Any other error: stderr
  `init: cannot create <path>`, exit 2 (no partial file left: remove it if creation succeeded but the write failed).
- Content: exactly `{"sources":[]}` plus a newline (valid JSON; loads as zero sources).
- Success: stdout two lines, exit 0:
  `Created <path>`
  `Next: add a source (see README "Write a source"), e.g. {"name":"example","argv":["/absolute/path/to/source"]}`
- Paths printed through `t_rex::clean(…, 200)`.
- No `unsafe`, no new crate.

### 2. Zero sources is valid; no source means success

- `validate` accepts `0..=16` sources.
- A missing default config and a config with zero sources behave the same: `--once` prints the empty snapshot and the
  hint line, and **exits 0** (operator: t-rex must work when no agent is configured). The TUI starts and shows the hint
  in the status bar, as today.
- `once_run` exits 1 only when at least one source is configured and every configured source failed.
- Hint text (both `--once` and the TUI): `No sources configured. Run 't-rex init' to create <path>, then add a source.`
  with `<path>` the resolved default path (cleaned), or `No sources configured. Add a source to <path>.` when the file
  already exists with zero sources. When no path resolves, `<path>` is `$HOME/.config/t-rex/sources.json` literally.
- Plain `t-rex` and `t-rex --once` never create, modify or chmod anything.

### 3. Defaults

`interval_secs` default 30 (was 10), `timeout_secs` default 60 (was 30); validation ranges unchanged (2-600, 1-120).

### 4. Docs

`README.md`: a `## Set up` section before `## Run` (`t-rex init`, what it creates and its modes, that it never
overwrites, then add a source); the example line uses `"interval_secs":30,"timeout_secs":60`; state that t-rex runs
with zero sources (shows an empty view). Usage line updated.

## Tests (names exact; `cargo test`)

New file `tests/init.rs` (binary run via `env!("CARGO_BIN_EXE_t-rex")`, each test with its own temp `HOME` and
`XDG_CONFIG_HOME` set explicitly, and asserting first that the target path is inside the temp dir):
1. `init_creates_private_folder_and_starter_file` — fresh temp HOME, XDG unset (env removed): exit 0; `.config` and
   `.config/t-rex` are 0700; `sources.json` is 0600 with exactly `{"sources":[]}\n`; stdout `Created <path>` and the
   `Next:` line; then `t-rex --once` with the same HOME exits 0 and prints `nothing running`.
2. `init_honours_xdg_and_config_flag` — with XDG set: file under `$XDG/t-rex/`; with `--config <tmp>/a/b/s.json`:
   file there, `a` and `b` 0700; nothing created under HOME in either case.
3. `init_never_overwrites_or_follows_links` — existing file (content `{"keep":1}`): exit 1, the `already exists` line,
   content and mode unchanged; symlink at the path to a file elsewhere: exit 1, the target unchanged; dangling symlink:
   exit 1, the link target still absent.
4. `init_refuses_unsafe_directory` — parent directory 0770 and 0757: exit 2, `init: unsafe permissions`, no file
   created, directory mode unchanged; parent directory is a symlink to a 0700 directory: exit 2, no file in the target.
5. `init_usage_errors` — `init --once`, `init extra`, `init --config` (no value), `init --config a --config b`, and
   `--once init`: exit 2 with the usage line, nothing created.
6. `init_without_any_home_fails_cleanly` — `HOME` and `XDG_CONFIG_HOME` removed, no `--config`: exit 2, the `cannot
   find a config directory` line.
7. `no_agent_configured_is_a_working_state` — (a) no config file at all, (b) a `{"sources":[]}` file, each with
   `--once`: exit 0, `Agents`, `nothing running`, `Needs you`, `nothing waiting`, and the matching hint line naming the
   resolved path (XDG path when XDG is set); (c) in both cases the temp HOME and XDG trees are byte-identical before
   and after (nothing written). Positive control in the same test: a config with one source whose program fails exits
   1.
8. `defaults_are_thirty_and_sixty` (unit test in `config.rs`) — a source without `interval_secs`/`timeout_secs`
   deserialises to 30 and 60; explicit values are kept.

Changed existing tests:
- `config.rs` `config_validates_and_checks_permissions`: `Config { sources: vec![] }` moves from the invalid list to
  a valid assertion; the 17-source case stays invalid.
- `tests/once.rs` `once_survives_failed_sources` (:140-153): the no-config case now expects exit 0 and the new hint
  text.
- `src/ui.rs` empty-sources test (if it asserts the old text): new text.

## Files

| File | Change |
|---|---|
| `src/main.rs` | `init` argument handling, `init` command, exit codes, hint text |
| `src/config.rs` | `config_path`, `0..=16`, defaults 30/60, unit tests |
| `src/ui.rs` | hint text |
| `tests/init.rs` | new, tests 1-6 |
| `tests/once.rs` | test 7 added; no-config case updated |
| `README.md` | `## Set up`, example, usage, zero sources |

## Proof owed before dispatch

- Done (Claude, 2026-12-10, read from `t-rex@b92ed096`): current behaviour above, with file:line.
- Claim (not yet proven on the deployed system): `OpenOptions::create_new` maps to `O_CREAT|O_EXCL`, and POSIX says
  `open` with both flags fails with `EEXIST` when the path is a symbolic link, whatever it points to. Test 3 proves it
  on macOS (m4) and Linux CI; if it fails there, stop and report rather than adding a separate symlink check.

## Rules

`cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --locked`, `cargo deny check`; no
`unsafe`; no new dependency; `tests/static_scan.rs` stays green (no agent names, no shell, no sockets); LF.

## What NOT to Do

- Do NOT write, create or chmod anything outside `t-rex init`; plain `t-rex` stays read-only.
- Do NOT chmod an existing directory or file; refuse instead.
- Do NOT add a crate, `unsafe`, a shell call, or any agent or product name.
- Do NOT change the source protocol, the TUI layout, or the validation ranges.
- Do NOT git add, commit or push; do NOT create a PR; do NOT skip hooks.
- Do NOT modify files outside the Files table.

## Definition of Done

- [ ] Changes 1-4; tests 1-8 and the changed tests pass; the four gates pass.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `feat: t-rex init, zero sources valid, 30 s/60 s defaults`.)

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex init creates the config folder (0700) and a starter sources.json (0600) with no sources, prints the path and the next step, and honours XDG_CONFIG_HOME and --config
  - id: M2
    text: t-rex with no config, or with zero sources, runs and shows an empty view with a hint naming the real path; --once exits 0 in that case
  - id: M3
    text: sources without explicit timings refresh every 30 s with a 60 s timeout
must_not:
  - id: N1
    text: init overwrites or follows anything at the config path, or accepts a parent directory others can write or that is a symlink
    red_on_prefix: no init before this change (tests 1-6 fail); mutants M-a (create instead of create_new) red on 3, M-b (skip the directory check) red on 4, M-c (metadata instead of symlink_metadata for the directory) red on 4 (symlink case)
  - id: N2
    text: init leaves a group- or world-readable file or folder, or chmods an existing directory
    red_on_prefix: mutants M-d (no mode on the file) red on 1, M-e (no mode on DirBuilder) red on 1, M-f (set_permissions 0700 on an existing directory) red on 4
  - id: N3
    text: plain t-rex writes anything, or treats "no agent configured" as a failure
    red_on_prefix: pre-fix code exits 1 on no config (test 7 red); mutants M-g (call init when no config) red on 7(c), M-h (exit 1 when sources are empty) red on 7, M-i (validate keeps 1..=16) red on 7(b)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude - on m4 outside the worker sandbox, cargo fmt --check, clippy -D warnings, cargo test --locked, cargo deny check; pre-fix red (tests 1-7); mutants M-a..M-i applied (count==1) and each red on its named test; CI green on the pushed branch
    intent: "Tests show that 't-rex init' sets up a private settings folder and an empty settings file without ever overwriting or following anything already there, that t-rex runs and shows an empty screen with a clear hint when no agent is set up, and that plain t-rex never writes anything."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: by the operator on m4 - with the existing config moved aside (mv ~/.config/t-rex/sources.json ~/.config/t-rex/sources.json.bak), run t-rex --once (empty view, hint, exit 0), then t-rex init (Created line), t-rex init again (already exists, exit 1), then move the backup back
    intent: "You run t-rex with no settings and see an empty screen with a hint instead of an error, run 't-rex init' once to create the settings file, and a second run tells you it already exists and leaves it alone."
interface:
  - t-rex init [--config PATH]
  - t-rex [--config PATH] [--once] (zero sources valid; --once exit 0 with no sources)
```
